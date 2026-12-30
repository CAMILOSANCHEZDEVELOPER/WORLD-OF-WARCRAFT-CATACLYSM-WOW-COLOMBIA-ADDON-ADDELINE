--[[
  Addeline Recount (medidor)  -  by Camilo Andres Serrano Sanchez (Addeline)

  Medidor de dano y sanacion en espanol, con colores e iconos de clase.
    * Acumula TODO desde la ultima vez que reiniciaste (reinicio manual).
    * Al entrar a una BG pregunta si quieres reiniciar los datos.
    * Modos: Dano hecho, Sanacion, Dano recibido, Muertes, Interrupciones,
      Disipar/Purgar  (clic en el titulo o en las flechas).
    * Pasa el mouse por una barra para ver el desglose por hechizo.
    * Abrir / cerrar:  /adelinerecount
]]

Addeline.RegisterModule("Addeline_Recount", "medidor", "Addeline Recount (medidor)",
    "Medidor de daño/sanación en español con colores e íconos de clase.", "/adelinerecount",
function()

AddelineMedidorDB = AddelineMedidorDB or {}
local DB = AddelineMedidorDB
local defaults = { mode = 1, point = nil, width = 300, height = 210, locked = false,
                   shown = true, askReset = true }
for k, v in pairs(defaults) do if DB[k] == nil then DB[k] = v end end

local band = bit.band
local floor = math.floor
local GROUP = 0x7   -- COMBATLOG_OBJECT_AFFILIATION_MINE | PARTY | RAID
local TYPE_PLAYER = COMBATLOG_OBJECT_TYPE_PLAYER
local TYPE_PETLIKE = COMBATLOG_OBJECT_TYPE_PET + COMBATLOG_OBJECT_TYPE_GUARDIAN
local ROW_H = 17

local function Print(m) DEFAULT_CHAT_FRAME:AddMessage("|cffcc66ffAddeline Recount|r: " .. m) end

local MODES = {
    { key = "dmg",    name = "Daño hecho",       rate = "DPS" },
    { key = "heal",   name = "Sanación",         rate = "HPS" },
    { key = "taken",  name = "Daño recibido" },
    { key = "deaths", name = "Muertes",          count = true },
    { key = "ints",   name = "Interrupciones",   count = true },
    { key = "disp",   name = "Disipar / Purgar", count = true },
}

------------------------------------------------------------------------
-- Datos
------------------------------------------------------------------------
local data
local owners = {}       -- [guid mascota] = guid del dueno
local classes = {}      -- [guid] = CLASE   (solo se guarda cuando se conoce)
local names = {}        -- [guid] = nombre  (del grupo/banda o del registro)
local dirty = true

local function Known(n)
    return n and n ~= "" and n ~= UNKNOWN and n ~= UNKNOWNOBJECT
end

-- los ultimos 5 borrados se guardan para poder recuperarlos (mientras el juego este abierto)
local MAX_UNDO = 5
local history = {}   -- [1] = el borrado mas reciente

local function SaveToHistory()
    if not data or not next(data.players) then return end
    table.insert(history, 1, { data = data, time = date("%H:%M"), zone = GetRealZoneText() or "" })
    while #history > MAX_UNDO do table.remove(history) end
end

local function ResetAll(keepCopy)
    if keepCopy then SaveToHistory() end
    data = { players = {}, start = GetTime() }
    dirty = true
end
ResetAll()

-- Nombre real a partir del GUID. Antes se guardaba el nombre del PRIMER
-- evento, que a veces llega como "Entidad desconocida"; ahora se busca en el
-- grupo/banda y en el juego cada vez que haga falta.
local function NameOf(guid, fallback)
    if names[guid] then return names[guid] end
    local ok, _, _, _, _, _, n, realm = pcall(GetPlayerInfoByGUID, guid)
    if ok and Known(n) then
        n = (realm and realm ~= "") and (n .. "-" .. realm) or n
        names[guid] = n
        return n
    end
    if Known(fallback) then names[guid] = fallback; return fallback end
    return fallback or UNKNOWN
end

local function ClassOf(guid)
    if not guid then return nil end
    if classes[guid] then return classes[guid] end
    local ok, _, eng = pcall(GetPlayerInfoByGUID, guid)
    if ok and eng then classes[guid] = eng; return eng end
    return nil
end

local function ShortName(n) return n and (n:gsub("%-.*$", "")) or "?" end

local function Remember(unit)
    local g = UnitGUID(unit)
    if not g then return end
    local n = GetUnitName(unit, true)
    if Known(n) then names[g] = n end
    local _, c = UnitClass(unit)
    if c then classes[g] = c end
end

local function ScanRoster()
    local function add(unit, petUnit)
        Remember(unit)
        local pg = UnitGUID(petUnit)
        if pg then owners[pg] = UnitGUID(unit) end
    end
    add("player", "pet")
    for i = 1, GetNumRaidMembers() do add("raid" .. i, "raidpet" .. i) end
    for i = 1, GetNumPartyMembers() do add("party" .. i, "partypet" .. i) end
    dirty = true
end

-- guid del "dueno" del evento (las mascotas y totems suman al dueno)
local function Resolve(guid, name, flags)
    if not guid or not flags or band(flags, GROUP) == 0 then return nil end
    if band(flags, TYPE_PLAYER) > 0 then
        if Known(name) and not names[guid] then names[guid] = name end
        return guid
    end
    -- mascotas, totems e invocaciones: su dano se suma al dueno.
    -- Si no se sabe quien es el dueno, se ignora (nunca sale como fila aparte).
    return owners[guid]
end

local function Entry(guid)
    local p = data.players[guid]
    if not p then
        p = { guid = guid, dmg = 0, heal = 0, over = 0, taken = 0, deaths = 0,
              ints = 0, disp = 0, active = 0, last = nil,
              sp = { dmg = {}, heal = {}, taken = {}, ints = {}, disp = {} } }
        data.players[guid] = p
    end
    return p
end

local function Add(field, guid, amount, spell, activity)
    local p = Entry(guid)
    p[field] = p[field] + amount
    if spell and p.sp[field] then p.sp[field][spell] = (p.sp[field][spell] or 0) + amount end
    if activity then
        local now = GetTime()
        if p.last then
            local gap = now - p.last
            p.active = p.active + ((gap < 3.5) and gap or 1)
        else
            p.active = p.active + 1
        end
        p.last = now
    end
    dirty = true
end

local DMG = { SPELL_DAMAGE = true, SPELL_PERIODIC_DAMAGE = true, RANGE_DAMAGE = true,
              DAMAGE_SHIELD = true, DAMAGE_SPLIT = true }
local HEAL = { SPELL_HEAL = true, SPELL_PERIODIC_HEAL = true }

local function OnCLEU(...)
    local _, ev, _, sG, sN, sF, _, dG, dN, dF = ...
    if ev == "SPELL_SUMMON" then
        if sF and band(sF, GROUP) > 0 and dG then owners[dG] = owners[sG] or sG end
        return
    end

    local amount, spell
    if ev == "SWING_DAMAGE" then
        amount, spell = select(12, ...), "Ataque cuerpo a cuerpo"
    elseif DMG[ev] then
        spell, amount = select(13, ...), select(15, ...)
    end
    if amount then
        local g = Resolve(sG, sN, sF)
        if g and band(dF or 0, GROUP) == 0 then Add("dmg", g, amount, spell, true) end
        if dF and band(dF, GROUP) > 0 and band(dF, TYPE_PLAYER) > 0 then
            if Known(dN) and not names[dG] then names[dG] = dN end
            local who = (Known(sN) and ShortName(sN) or "?") .. ": " .. (spell or "?")
            Add("taken", dG, amount, who, false)
        end
        return
    end

    if HEAL[ev] then
        local g = Resolve(sG, sN, sF)
        if not g then return end
        local hSpell, hAmount, over = select(13, ...), select(15, ...), select(16, ...)
        local eff = (hAmount or 0) - (over or 0)
        if eff > 0 then Add("heal", g, eff, hSpell, true) end
        if over and over > 0 then Add("over", g, over, nil, false) end
    elseif ev == "SPELL_INTERRUPT" then
        local g = Resolve(sG, sN, sF)
        if g then Add("ints", g, 1, select(16, ...), false) end
    elseif ev == "SPELL_DISPEL" or ev == "SPELL_STOLEN" then
        local g = Resolve(sG, sN, sF)
        if g then Add("disp", g, 1, select(16, ...), false) end
    elseif ev == "UNIT_DIED" then
        if dF and band(dF, GROUP) > 0 and band(dF, TYPE_PLAYER) > 0 then
            if Known(dN) and not names[dG] then names[dG] = dN end
            Add("deaths", dG, 1, nil, false)
        end
    end
end

------------------------------------------------------------------------
-- Formato
------------------------------------------------------------------------
local function Short(n)
    if n >= 1e6 then return ("%.2fM"):format(n / 1e6) end
    if n >= 1e4 then return ("%.1fk"):format(n / 1e3) end
    return tostring(floor(n + 0.5))
end

local function Sorted(key)
    local list, total = {}, 0
    for _, p in pairs(data.players) do
        local v = p[key] or 0
        if v > 0 then list[#list + 1] = p; total = total + v end
    end
    table.sort(list, function(a, b) return a[key] > b[key] end)
    return list, total
end

------------------------------------------------------------------------
-- Ventana
------------------------------------------------------------------------
local f = CreateFrame("Frame", "AddelineMedidorFrame", UIParent)
f:SetSize(DB.width, DB.height)
f:SetFrameStrata("MEDIUM")
f:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 },
})
f:SetBackdropColor(0.03, 0.02, 0.06, 0.82)
f:SetBackdropBorderColor(0.55, 0.3, 0.8, 0.9)
f:SetMovable(true); f:SetResizable(true); f:SetClampedToScreen(true)
f:SetMinResize(200, 90); f:SetMaxResize(600, 700)
f:EnableMouse(true)
f:EnableMouseWheel(true)
if DB.point then
    f:SetPoint(DB.point[1], UIParent, DB.point[2], DB.point[3], DB.point[4])
else
    f:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -200, 220)
end

local function SavePos()
    local p, _, rp, x, y = f:GetPoint()
    DB.point = { p, rp, x, y }
    DB.width, DB.height = f:GetWidth(), f:GetHeight()
end

-- barra de titulo
local header = CreateFrame("Frame", nil, f)
header:SetPoint("TOPLEFT", 1, -1); header:SetPoint("TOPRIGHT", -1, -1)
header:SetHeight(22)
local hbg = header:CreateTexture(nil, "BACKGROUND")
hbg:SetAllPoints(); hbg:SetTexture(0.35, 0.12, 0.5, 0.95)
header:EnableMouse(true)
header:RegisterForDrag("LeftButton")
header:SetScript("OnDragStart", function() if not DB.locked then f:StartMoving() end end)
header:SetScript("OnDragStop", function() f:StopMovingOrSizing(); SavePos() end)

local menu = CreateFrame("Frame", "AddelineMedidorMenu", UIParent, "UIDropDownMenuTemplate")

local Refresh   -- se define mas abajo
local lastBtn
local function IconButton(tex, tip, onClick, size)
    local b = CreateFrame("Button", nil, header)
    size = size or 16
    b:SetSize(size, size)
    b:SetNormalTexture(tex)
    b:SetPushedTexture(tex)
    b:GetPushedTexture():SetVertexColor(0.6, 0.6, 0.6)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText(tip, 1, 1, 1, 1, true); GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if lastBtn then b:SetPoint("RIGHT", lastBtn, "LEFT", -3, 0)
    else b:SetPoint("RIGHT", header, "RIGHT", -3, 0) end
    lastBtn = b
    return b
end

StaticPopupDialogs["ADDELINE_MEDIDOR_RESET"] = {
    text = "¿Reiniciar todos los datos de Addeline Recount?",
    button1 = "Reiniciar", button2 = "Cancelar",
    OnAccept = function() ResetAll(true); Refresh(); Print("datos reiniciados (puedes recuperarlos con el botón de flecha)") end,
    timeout = 0, whileDead = 1, hideOnEscape = 1,
}

-- Reporte al chat: varios jugadores por mensaje y espaciados (antispam).
-- OJO: el chat del WoW rechaza mensajes que tengan el caracter "|".
local sendQueue = {}
local sender = CreateFrame("Frame")
sender:SetScript("OnUpdate", function()
    local q = sendQueue[1]
    if q and GetTime() >= q.at then
        table.remove(sendQueue, 1)
        SendChatMessage(q.msg, q.chan)
    end
end)

local function AutoChannel()
    local _, itype = IsInInstance()
    if itype == "pvp" then return "BATTLEGROUND" end
    if GetNumRaidMembers() > 0 then return "RAID" end
    if GetNumPartyMembers() > 0 then return "PARTY" end
    return "SAY"
end

local function Report(chan)
    chan = chan or AutoChannel()
    local mode = MODES[DB.mode]
    local list, total = Sorted(mode.key)
    if #list == 0 then Print("no hay datos para compartir") return end
    local parts = {}
    for i = 1, math.min(10, #list) do
        local p = list[i]
        local v = p[mode.key]
        local rate = mode.rate and (Short(v / math.max(p.active, 1)) .. ", ") or ""
        parts[#parts + 1] = ("%d.%s %s (%s%d%%)"):format(i, ShortName(NameOf(p.guid)),
            mode.count and tostring(v) or Short(v), rate, floor(v / total * 100 + 0.5))
    end
    local msgs, cur = {}, "Addeline Recount - " .. mode.name .. ":"
    for i, part in ipairs(parts) do
        local sep = (i == 1) and " " or " - "
        if #cur + #sep + #part > 250 then msgs[#msgs + 1] = cur; cur = part
        else cur = cur .. sep .. part end
    end
    msgs[#msgs + 1] = cur
    local base = GetTime()
    for i, m in ipairs(msgs) do
        m = m:gsub("|", "/")   -- seguridad extra
        sendQueue[#sendQueue + 1] = { at = base + (i - 1) * 1.5, msg = m, chan = chan }
    end
end

local CHANNELS = {
    { "Campo de batalla", "BATTLEGROUND" }, { "Banda", "RAID" }, { "Grupo", "PARTY" },
    { "Hermandad", "GUILD" }, { "Decir", "SAY" },
}

-- botones (de derecha a izquierda)
local close = CreateFrame("Button", nil, header, "UIPanelCloseButton")
close:SetSize(24, 24)
close:SetPoint("RIGHT", header, "RIGHT", 2, 0)
close:SetScript("OnClick", function() DB.shown = false; f:Hide() end)
close:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Cerrar ventana\n|cffaaaaaaPara abrirla otra vez: /adelinerecount|r", 1, 1, 1, 1, true)
    GameTooltip:Show()
end)
close:SetScript("OnLeave", function() GameTooltip:Hide() end)
lastBtn = close

-- icono propio (el de Blizzard no existe en el cliente 4.3.4)
IconButton("Interface\\AddOns\\Addeline\\media\\reset",
    "|cffff6666Reiniciar datos|r\nBorra todo y empieza a contar de cero",
    function() StaticPopup_Show("ADDELINE_MEDIDOR_RESET") end)

-- recuperar lo borrado: menu con los ultimos 5 borrados
local function HistoryLabel(i, h)
    local top, topV, n = nil, 0, 0
    for guid, pl in pairs(h.data.players) do
        n = n + 1
        if pl.dmg > topV then top, topV = guid, pl.dmg end
    end
    local best = top and ("  |cffffd100" .. ShortName(NameOf(top)) .. "|r " .. Short(topV)) or ""
    return ("%d. %s  %s  (%d)%s"):format(i, h.time, h.zone, n, best)
end

local function Restore(i)
    local h = history[i]
    if not h then Print("no hay ese borrado para recuperar") return end
    table.remove(history, i)
    SaveToHistory()   -- lo que habia en la ventana tampoco se pierde
    while #history > MAX_UNDO do table.remove(history) end
    data = h.data
    dirty = true
    Refresh()
    Print(("recuperado: %s %s"):format(h.time, h.zone))
end

local function ShowHistoryMenu()
    local list = { { text = "Recuperar lo borrado", isTitle = true, notCheckable = true } }
    if #history == 0 then
        list[#list + 1] = { text = "|cff888888(no hay nada borrado todavía)|r", disabled = true, notCheckable = true }
    else
        for i, h in ipairs(history) do
            local idx = i
            list[#list + 1] = { text = HistoryLabel(i, h), notCheckable = true, func = function() Restore(idx) end }
        end
    end
    list[#list + 1] = { text = "Cancelar", notCheckable = true, func = function() CloseDropDownMenus() end }
    EasyMenu(list, menu, "cursor", 0, 0, "MENU")
end

IconButton("Interface\\Buttons\\UI-RotationLeft-Button-Up",
    "|cff66b3ffRecuperar lo borrado|r\nElige uno de los últimos 5 borrados para traerlo de vuelta",
    function() ShowHistoryMenu() end, 18)

IconButton("Interface\\ChatFrame\\UI-ChatIcon-Chat-Up",
    "|cff66ff66Compartir en el chat|r\nClic: top 10 al chat de la BG / banda / grupo\nClic derecho: elegir canal",
    function(self, btn)
        if btn == "RightButton" then
            local list = { { text = "Compartir en...", isTitle = true, notCheckable = true } }
            for _, c in ipairs(CHANNELS) do
                list[#list + 1] = { text = c[1], notCheckable = true, func = function() Report(c[2]) end }
            end
            EasyMenu(list, menu, "cursor", 0, 0, "MENU")
        else
            Report()
        end
    end, 18)

IconButton("Interface\\Icons\\INV_Misc_Note_01",
    "|cffcc99ffMensajes programados|r\nEscribe un mensaje y mándalo a La Fonda, General,\nHermandad, Grupo, Banda, Gritar... ya o cada N minutos",
    function() if AddelineComunicar then AddelineComunicar.Toggle() end end, 16)

IconButton("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up", "Modo siguiente",
    function() DB.mode = DB.mode % #MODES + 1; Refresh() end, 20)
IconButton("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up", "Modo anterior",
    function() DB.mode = (DB.mode - 2) % #MODES + 1; Refresh() end, 20)

-- titulo: clic para elegir modo
local titleBtn = CreateFrame("Button", nil, header)
titleBtn:SetPoint("LEFT", 4, 0)
titleBtn:SetPoint("RIGHT", lastBtn, "LEFT", -4, 0)
titleBtn:SetHeight(20)
titleBtn:RegisterForDrag("LeftButton")
titleBtn:SetScript("OnDragStart", function() if not DB.locked then f:StartMoving() end end)
titleBtn:SetScript("OnDragStop", function() f:StopMovingOrSizing(); SavePos() end)
local titleFS = titleBtn:CreateFontString(nil, "OVERLAY")
titleFS:SetFont("Fonts\\FRIZQT__.TTF", 11, "OUTLINE")
titleFS:SetPoint("LEFT", 0, 0)
titleFS:SetJustifyH("LEFT")
local arrow = titleBtn:CreateTexture(nil, "OVERLAY")
arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
arrow:SetSize(12, 12)
arrow:SetPoint("LEFT", titleFS, "RIGHT", 3, -1)
titleBtn:SetScript("OnClick", function()
    local list = { { text = "Ver...", isTitle = true, notCheckable = true } }
    for i, m in ipairs(MODES) do
        list[#list + 1] = { text = m.name, checked = (DB.mode == i), func = function() DB.mode = i; Refresh() end }
    end
    EasyMenu(list, menu, "cursor", 0, 0, "MENU")
end)
titleBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText("Clic para cambiar lo que se muestra", 1, 1, 1)
    GameTooltip:Show()
end)
titleBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- cuenta regresiva del proximo mensaje programado, al lado del titulo:
-- una pastilla pequena con un punto de color y los segundos que faltan
local badge = CreateFrame("Button", nil, header)
badge:SetHeight(14)
badge:SetPoint("LEFT", arrow, "RIGHT", 6, 1)
badge:SetFrameLevel(titleBtn:GetFrameLevel() + 3)
badge:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 },
})
badge:SetBackdropColor(0.07, 0.03, 0.12, 0.95)
badge:SetBackdropBorderColor(0.62, 0.38, 0.95, 0.85)
local badgeDot = badge:CreateTexture(nil, "OVERLAY")
badgeDot:SetTexture("Interface\\Buttons\\WHITE8X8")
badgeDot:SetSize(5, 5)
badgeDot:SetPoint("LEFT", 5, 0)
local badgeFS = badge:CreateFontString(nil, "OVERLAY")
badgeFS:SetFont("Fonts\\ARIALN.TTF", 10, "OUTLINE")
badgeFS:SetPoint("LEFT", badgeDot, "RIGHT", 4, 0)
badge:Hide()
badge:SetScript("OnClick", function() if AddelineComunicar then AddelineComunicar.Toggle() end end)
badge:SetScript("OnEnter", function(self)
    local C = AddelineComunicar
    local rem, chans, text, every = C and C.Next()
    if not rem then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Próximo mensaje programado", 0.8, 0.6, 1)
    GameTooltip:AddLine(chans .. "  |cff999999(cada " .. every .. ")|r", 1, 0.82, 0)
    GameTooltip:AddLine(text, 1, 1, 1, true)
    GameTooltip:AddLine("Clic: abrir los mensajes", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end)
badge:SetScript("OnLeave", function() GameTooltip:Hide() end)

local function BadgeTime(rem)
    rem = floor(rem)
    if rem < 60 then return rem .. "s" end
    if rem < 3600 then return ("%d:%02d"):format(floor(rem / 60), rem % 60) end
    return ("%dh%02d"):format(floor(rem / 3600), floor(rem % 3600 / 60))
end

local badgeAcc = 0
local badgeTicker = CreateFrame("Frame")
badgeTicker:SetScript("OnUpdate", function(self, e)
    badgeAcc = badgeAcc + e
    if badgeAcc < 0.2 then return end
    badgeAcc = 0
    local C = AddelineComunicar
    local rem = C and C.Next and C.Next()
    if not rem or not f:IsShown() then badge:Hide() return end
    badgeFS:SetText(BadgeTime(rem))
    badge:SetWidth(badgeFS:GetStringWidth() + 16)
    if rem <= 10 then
        -- ultimos 10 s: amarillo y el punto parpadea
        badgeFS:SetTextColor(1, 0.82, 0.2)
        badgeDot:SetVertexColor(1, 0.82, 0.2)
        badgeDot:SetAlpha((GetTime() % 1 < 0.5) and 1 or 0.25)
    else
        badgeFS:SetTextColor(0.85, 1, 0.85)
        badgeDot:SetVertexColor(0.25, 1, 0.45)
        badgeDot:SetAlpha(1)
    end
    badge:Show()
    -- si la ventana es angosta y choca con los botones, se esconde
    local r, l = badge:GetRight(), lastBtn:GetLeft()
    if r and l and r > l - 2 then badge:Hide() end
end)

-- agarradera para cambiar tamano
local grip = CreateFrame("Button", nil, f)
grip:SetSize(14, 14)
grip:SetPoint("BOTTOMRIGHT", -1, 1)
grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
grip:SetScript("OnMouseDown", function() if not DB.locked then f:StartSizing("BOTTOMRIGHT") end end)
grip:SetScript("OnMouseUp", function() f:StopMovingOrSizing(); SavePos(); Refresh() end)

local credit = f:CreateFontString(nil, "OVERLAY")
credit:SetFont("Fonts\\FRIZQT__.TTF", 8)
credit:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -2, -1)
credit:SetText("|cffcc66ffAddeline Recount|r |cff999999by Addeline|r")

-- filas
local rows = {}
local offset = 0
local CLASS_TEX = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"

local function Row(i)
    local r = rows[i]
    if r then return r end
    r = CreateFrame("StatusBar", nil, f)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", header, "BOTTOMLEFT", ROW_H + 3, -2 - (i - 1) * (ROW_H + 1))
    r:SetPoint("RIGHT", f, "RIGHT", -3, 0)
    r:SetStatusBarTexture("Interface\\RaidFrame\\Raid-Bar-Hp-Fill")
    r:SetMinMaxValues(0, 1)
    local bg = r:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetTexture(1, 1, 1, 0.07)
    local icon = r:CreateTexture(nil, "ARTWORK")
    icon:SetSize(ROW_H, ROW_H)
    icon:SetPoint("RIGHT", r, "LEFT", -1, 0)
    icon:SetTexture(CLASS_TEX)
    r.icon = icon
    local left = r:CreateFontString(nil, "OVERLAY")
    left:SetFont("Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
    left:SetPoint("LEFT", 4, 0)
    left:SetJustifyH("LEFT")
    r.left = left
    local right = r:CreateFontString(nil, "OVERLAY")
    right:SetFont("Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
    right:SetPoint("RIGHT", -4, 0)
    right:SetJustifyH("RIGHT")
    left:SetPoint("RIGHT", right, "LEFT", -4, 0)
    r.right = right
    r:EnableMouse(true)
    r:SetScript("OnEnter", function(self)
        local p, mode = self.player, MODES[DB.mode]
        if not p then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        local cl = ClassOf(p.guid)
        local c = cl and RAID_CLASS_COLORS[cl]
        GameTooltip:AddLine(ShortName(NameOf(p.guid)), c and c.r or 1, c and c.g or 1, c and c.b or 1)
        local v = p[mode.key]
        GameTooltip:AddDoubleLine(mode.name, mode.count and tostring(v) or Short(v), 1, 0.82, 0, 1, 1, 1)
        if mode.rate then
            GameTooltip:AddDoubleLine(mode.rate, Short(v / math.max(p.active, 1)), 1, 0.82, 0, 1, 1, 1)
            GameTooltip:AddDoubleLine("Tiempo activo", ("%d s"):format(p.active), 1, 0.82, 0, 1, 1, 1)
        end
        if mode.key == "heal" and p.over > 0 then
            GameTooltip:AddDoubleLine("Sobrecuración", ("%s (%.0f%%)"):format(Short(p.over),
                p.over / (p.heal + p.over) * 100), 1, 0.82, 0, 1, 1, 1)
        end
        local sp = p.sp[mode.key]
        if sp then
            local l = {}
            for name, amt in pairs(sp) do l[#l + 1] = { name, amt } end
            table.sort(l, function(a, b) return a[2] > b[2] end)
            if #l > 0 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(mode.key == "taken" and "Quién y con qué:" or "Por hechizo:", 0.8, 0.6, 1)
            end
            for i = 1, math.min(10, #l) do
                GameTooltip:AddDoubleLine(l[i][1], ("%s  |cffaaaaaa%.1f%%|r"):format(
                    mode.count and tostring(l[i][2]) or Short(l[i][2]), l[i][2] / v * 100), 1, 1, 1, 1, 1, 1)
            end
        end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rows[i] = r
    return r
end

local playerName = UnitName("player")

Refresh = function()
    dirty = false
    local mode = MODES[DB.mode]
    titleFS:SetText("|cffffffff" .. mode.name .. "|r")
    local list, total = Sorted(mode.key)
    local maxRows = math.max(1, floor((f:GetHeight() - 28) / (ROW_H + 1)))
    if offset > math.max(0, #list - maxRows) then offset = math.max(0, #list - maxRows) end
    local top = list[1] and list[1][mode.key] or 1
    for i = 1, math.max(maxRows, #rows) do
        local p = list[i + offset]
        if i <= maxRows and p then
            local r = Row(i)
            local v = p[mode.key]
            local cl = ClassOf(p.guid)
            local c = cl and RAID_CLASS_COLORS[cl]
            if c then r:SetStatusBarColor(c.r, c.g, c.b, 0.9) else r:SetStatusBarColor(0.5, 0.5, 0.5, 0.9) end
            r:SetValue(v / top)
            local coords = cl and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[cl]
            if coords then r.icon:SetTexCoord(unpack(coords)); r.icon:Show() else r.icon:Hide() end
            local nm = ShortName(NameOf(p.guid))
            if nm == playerName then nm = "|cffffd100" .. nm .. "|r" end
            r.left:SetText(("%d. %s"):format(i + offset, nm))
            local pct = v / total * 100
            if mode.rate then
                r.right:SetText(("%s (%s, %.1f%%)"):format(Short(v), Short(v / math.max(p.active, 1)), pct))
            elseif mode.count then
                r.right:SetText(("%d (%.0f%%)"):format(v, pct))
            else
                r.right:SetText(("%s (%.1f%%)"):format(Short(v), pct))
            end
            r.player = p
            r:Show()
        elseif rows[i] then
            rows[i].player = nil
            rows[i]:Hide()
        end
    end
end

f:SetScript("OnMouseWheel", function(self, delta)
    offset = math.max(0, offset - delta)
    Refresh()
end)
f:SetScript("OnSizeChanged", function() Refresh() end)

local acc = 0
f:SetScript("OnUpdate", function(self, e)
    acc = acc + e
    if acc < 0.5 then return end
    acc = 0
    if dirty then Refresh() end
end)

------------------------------------------------------------------------
-- Pregunta al entrar a una BG: ¿reiniciar datos?
------------------------------------------------------------------------
local ask = CreateFrame("Frame", "AddelineMedidorAsk", UIParent)
ask:SetSize(230, 54)
ask:SetFrameStrata("DIALOG")
ask:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 },
})
ask:SetBackdropColor(0.05, 0.02, 0.1, 0.92)
ask:SetBackdropBorderColor(0.7, 0.4, 1, 1)
ask:Hide()
local askText = ask:CreateFontString(nil, "OVERLAY")
askText:SetFont("Fonts\\FRIZQT__.TTF", 11, "OUTLINE")
askText:SetPoint("TOP", 0, -7)
askText:SetText("Nueva BG: ¿reiniciar los datos?")
local yes = CreateFrame("Button", nil, ask, "UIPanelButtonTemplate")
yes:SetSize(100, 20); yes:SetPoint("BOTTOMLEFT", 10, 7)
yes:SetText("Reiniciar")
yes:SetScript("OnClick", function() ResetAll(true); Refresh(); ask:Hide(); Print("datos reiniciados (puedes recuperarlos con el botón de flecha)") end)
local no = CreateFrame("Button", nil, ask, "UIPanelButtonTemplate")
no:SetSize(100, 20); no:SetPoint("BOTTOMRIGHT", -10, 7)
no:SetText("Mantener")
no:SetScript("OnClick", function() ask:Hide() end)
local askShownAt
ask:SetScript("OnUpdate", function(self)
    if askShownAt and GetTime() - askShownAt > 45 then self:Hide() end
end)
local function ShowAsk()
    ask:ClearAllPoints()
    if f:IsShown() then ask:SetPoint("BOTTOM", f, "TOP", 0, 4)
    else ask:SetPoint("TOP", UIParent, "TOP", 0, -120) end
    askShownAt = GetTime()
    ask:Show()
end

------------------------------------------------------------------------
-- Eventos
------------------------------------------------------------------------
local wasPvP = false
local ev = CreateFrame("Frame")
ev:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("RAID_ROSTER_UPDATE")
ev:RegisterEvent("PARTY_MEMBERS_CHANGED")
ev:RegisterEvent("UNIT_PET")
ev:SetScript("OnEvent", function(self, event, ...)
    if event == "COMBAT_LOG_EVENT_UNFILTERED" then
        OnCLEU(...)
    elseif event == "PLAYER_ENTERING_WORLD" then
        local _, itype = IsInInstance()
        local isPvP = (itype == "pvp" or itype == "arena")
        if isPvP and not wasPvP and DB.askReset and next(data.players) then ShowAsk() end
        wasPvP = isPvP
        ScanRoster()
    else
        ScanRoster()
    end
end)

if DB.shown then f:Show() else f:Hide() end
Refresh()

------------------------------------------------------------------------
-- Comandos: /adelinerecount
------------------------------------------------------------------------
local function OnOff(v) return v and "|cff33ff33on|r" or "|cffff3333off|r" end
SLASH_ADDELINEMEDIDOR1 = "/adelinerecount"
SLASH_ADDELINEMEDIDOR2 = "/addelinerecount"
SLASH_ADDELINEMEDIDOR3 = "/medidor"
SlashCmdList.ADDELINEMEDIDOR = function(msg)
    local cmd = strlower(msg or "")
    if cmd == "" then
        DB.shown = not f:IsShown()
        if DB.shown then f:Show(); Refresh() else f:Hide() end
    elseif cmd == "reset" or cmd == "reiniciar" then
        StaticPopup_Show("ADDELINE_MEDIDOR_RESET")
    elseif cmd:match("^recuperar") then
        local n = tonumber(cmd:match("(%d+)"))
        if n then Restore(n)
        elseif #history == 0 then Print("no hay nada borrado todavía")
        else
            Print("borrados guardados (escribe |cffffd100/adelinerecount recuperar N|r):")
            for i, h in ipairs(history) do Print("  " .. HistoryLabel(i, h)) end
        end
    elseif cmd == "bloquear" then
        DB.locked = not DB.locked; Print("ventana bloqueada " .. OnOff(DB.locked))
    elseif cmd == "preguntar" then
        DB.askReset = not DB.askReset; Print("preguntar si reiniciar al entrar a BG " .. OnOff(DB.askReset))
    elseif cmd == "compartir" then
        Report()
    elseif cmd == "mensajes" then
        if AddelineComunicar then AddelineComunicar.Toggle() end
    else
        Print("comandos:")
        Print("  /adelinerecount - abrir / cerrar la ventana")
        Print("  /adelinerecount reiniciar - borrar los datos")
        Print("  /adelinerecount recuperar - ver / traer de vuelta los últimos 5 borrados")
        Print("  /adelinerecount compartir - top 10 al chat")
        Print("  /mensajes - mensajes programados a La Fonda, General, Hermandad... (/mensajes parar)")
        Print("  /adelinerecount bloquear - fijar la ventana (" .. (DB.locked and "on" or "off") .. ")")
        Print("  /adelinerecount preguntar - preguntar al entrar a BG (" .. (DB.askReset and "on" or "off") .. ")")
    end
end

end)
