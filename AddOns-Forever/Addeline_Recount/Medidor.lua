--[[
  Addeline Recount (medidor)  -  by Camilo Andres Serrano Sanchez (Addeline)

  Medidor de dano y sanacion en espanol, con colores e iconos de clase.
    * Los datos los cuenta el medidor del propio juego. En combate se ven los
      totales y el DPS; porcentajes y hechizos salen al terminar el combate.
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

local floor = math.floor
local CanRead = Addeline.CanRead
local ROW_H = 17

local function Print(m) DEFAULT_CHAT_FRAME:AddMessage("|cffcc66ffAddeline Recount|r: " .. m) end

local T = Enum.DamageMeterType
local OVERALL = Enum.DamageMeterSessionType.Overall
local MODES = {
    { key = "dmg",    name = "Daño hecho",       rate = "DPS", t = T.DamageDone },
    { key = "heal",   name = "Sanación",         rate = "HPS", t = T.HealingDone },
    { key = "taken",  name = "Daño recibido",                  t = T.DamageTaken },
    { key = "deaths", name = "Muertes",          count = true, t = T.Deaths },
    { key = "ints",   name = "Interrupciones",   count = true, t = T.Interrupts },
    { key = "disp",   name = "Disipar / Purgar", count = true, t = T.Dispels },
}

------------------------------------------------------------------------
-- Datos: los cuenta el propio juego (C_DamageMeter). En combate vienen
-- protegidos: se pueden mostrar, pero no leer, sumar ni comparar.
------------------------------------------------------------------------
local dirty = true
local base               -- lo recuperado de un borrado; se suma a lo que va contando el juego
local MAX_UNDO = 5
local history = {}       -- [1] = el borrado mas reciente

local function ShortName(n) return n and (n:gsub("%-.*$", "")) or "?" end

local function Session(mode)
    local ok, s = pcall(C_DamageMeter.GetCombatSessionFromType, OVERALL, mode.t)
    return ok and s or nil
end

-- quien mato y con que, segun el resumen de muerte del juego
local function RecapText(id)
    if not id or id == 0 then return "?" end
    local ok, evs = pcall(C_DeathRecap.GetRecapEvents, id)
    local e = ok and evs and evs[1]
    if not e or not CanRead(e.sourceName) or not CanRead(e.spellName) then return "?" end
    return (e.sourceName and ShortName(e.sourceName) or "?") .. ": " .. (e.spellName or "Ataque cuerpo a cuerpo")
end

-- lista de jugadores del modo. En combate (readable = false) cada valor se
-- entrega tal cual para pintarlo; fuera de combate se ordena y se suma.
local function Live(mode)
    local s = Session(mode)
    local src = s and s.combatSources or {}
    if #src == 0 then return {}, 0, 0, true end
    for _, c in ipairs(src) do
        if not (CanRead(c.totalAmount) and CanRead(c.name) and CanRead(c.sourceGUID) and CanRead(c.amountPerSecond)) then
            return src, s.totalAmount, s.maxAmount, false
        end
    end
    local list, by = {}, {}
    for _, c in ipairs(src) do
        local id = c.sourceGUID or c.name or "?"
        local p = by[id]
        if not p then
            p = { id = id, guid = c.sourceGUID, creature = c.sourceCreatureID, name = c.name or UNKNOWN,
                  class = c.classFilename, me = c.isLocalPlayer, v = 0, active = 0, live = true }
            by[id] = p
            list[#list + 1] = p
        end
        if mode.key == "deaths" then
            -- el juego entrega una fila por cada muerte
            p.v = p.v + 1
            p.sp = p.sp or {}
            local who = RecapText(c.deathRecapID)
            p.sp[who] = (p.sp[who] or 0) + 1
        else
            p.v = p.v + c.totalAmount
            if c.amountPerSecond and c.amountPerSecond > 0 then
                p.active = p.active + c.totalAmount / c.amountPerSecond
            end
        end
    end
    return list, nil, nil, true
end

-- desglose por hechizo
local function Spells(mode, p)
    local out = {}
    if p.live and mode.key ~= "deaths" then
        local ok, s = pcall(C_DamageMeter.GetCombatSessionSourceFromType, OVERALL, mode.t, p.guid, p.creature)
        for _, sp in ipairs(ok and s and s.combatSpells or {}) do
            local d = sp.combatSpellDetails
            if CanRead(sp.totalAmount) and CanRead(sp.spellID) then
                local n = sp.spellID and C_Spell.GetSpellName(sp.spellID) or "Ataque cuerpo a cuerpo"
                local who = d and d.unitName
                if mode.key == "taken" and CanRead(who) and who and who ~= "" then n = ShortName(who) .. ": " .. n end
                if CanRead(sp.creatureName) and sp.creatureName and sp.creatureName ~= "" then
                    n = n .. " (" .. sp.creatureName .. ")"
                end
                out[n] = (out[n] or 0) + sp.totalAmount
            end
        end
    end
    for n, v in pairs(p.sp or {}) do out[n] = (out[n] or 0) + v end
    return out
end

local function Load(mode)
    local list, total, top, readable = Live(mode)
    if not readable then return list, total, top, false end
    local old = base and base[mode.key]
    if old then
        local by = {}
        for _, p in ipairs(list) do by[p.id] = p end
        for _, o in ipairs(old) do
            local p = by[o.id]
            if p then
                p.v, p.active = p.v + o.v, p.active + o.active
                local sp = {}
                for n, v in pairs(p.sp or {}) do sp[n] = v end
                for n, v in pairs(o.sp or {}) do sp[n] = (sp[n] or 0) + v end
                p.sp = sp
            else
                list[#list + 1] = { id = o.id, name = o.name, class = o.class, me = o.me, v = o.v, active = o.active, sp = o.sp }
            end
        end
    end
    local out = {}
    total = 0
    for _, p in ipairs(list) do
        if p.v > 0 then out[#out + 1] = p; total = total + p.v end
    end
    table.sort(out, function(a, b) return a.v > b.v end)
    return out, total, out[1] and out[1].v or 1, true
end

-- copia completa (todos los modos y hechizos); nil si el juego no deja leer
local function Snapshot()
    local snap, any = {}, false
    for _, mode in ipairs(MODES) do
        local list, _, _, readable = Load(mode)
        if not readable then return nil, true end
        snap[mode.key] = {}
        for i, p in ipairs(list) do
            any = true
            snap[mode.key][i] = { id = p.id, name = p.name, class = p.class, me = p.me, v = p.v,
                                  active = p.active, sp = Spells(mode, p) }
        end
    end
    return any and snap or nil, false
end

-- guarda lo que hay para poder recuperarlo; false si esta protegido
local function SaveToHistory()
    local snap, locked = Snapshot()
    if locked then return false end
    if snap then
        table.insert(history, 1, { data = snap, time = date("%H:%M"), zone = GetRealZoneText() or "" })
        while #history > MAX_UNDO do table.remove(history) end
    end
    return true
end

local function ResetAll()
    if not SaveToHistory() then
        Print("|cffff6666espera a salir de combate:|r así se puede guardar la copia para recuperarla")
        return false
    end
    base = nil
    C_DamageMeter.ResetAllCombatSessions()
    dirty = true
    return true
end

local function HasData()
    for _, mode in ipairs(MODES) do
        local s = Session(mode)
        if s and #s.combatSources > 0 then return true end
    end
    return base ~= nil
end

------------------------------------------------------------------------
-- Formato
------------------------------------------------------------------------
local function Short(n)
    if n >= 1e6 then return ("%.2fM"):format(n / 1e6) end
    if n >= 1e4 then return ("%.1fk"):format(n / 1e3) end
    return tostring(floor(n + 0.5))
end

-- valor protegido: el juego lo abrevia y lo pinta, el addon no lo ve
local function SetSecret(fs, v)
    local ok, t = pcall(AbbreviateLargeNumbers, v)
    if ok then fs:SetText(t) else fs:SetText(v) end
end

------------------------------------------------------------------------
-- Ventana
------------------------------------------------------------------------
local f = CreateFrame("Frame", "AddelineMedidorFrame", UIParent, "BackdropTemplate")
f:SetSize(DB.width, DB.height)
f:SetFrameStrata("MEDIUM")
f:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 },
})
f:SetBackdropColor(0.03, 0.02, 0.06, 0.82)
f:SetBackdropBorderColor(0.55, 0.3, 0.8, 0.9)
f:SetMovable(true); f:SetResizable(true); f:SetClampedToScreen(true)
f:SetResizeBounds(200, 90, 600, 700)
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
hbg:SetAllPoints(); hbg:SetColorTexture(0.35, 0.12, 0.5, 0.95)
header:EnableMouse(true)
header:RegisterForDrag("LeftButton")
header:SetScript("OnDragStart", function() if not DB.locked then f:StartMoving() end end)
header:SetScript("OnDragStop", function() f:StopMovingOrSizing(); SavePos() end)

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
    OnAccept = function()
        if ResetAll() then Print("datos reiniciados (puedes recuperarlos con el botón de flecha)") end
        Refresh()
    end,
    timeout = 0, whileDead = 1, hideOnEscape = 1,
}

-- Reporte al chat: varios jugadores por mensaje y espaciados (antispam).
-- OJO: el chat del WoW rechaza mensajes que tengan el caracter "|".
local sendQueue = {}
local sender = CreateFrame("Frame")
sender:SetScript("OnUpdate", function()
    local q = sendQueue[1]
    if q and GetTime() >= q.at and not Addeline.ChatLocked() then
        table.remove(sendQueue, 1)
        Addeline.Send(q.msg, q.chan)
    end
end)

local function AutoChannel()
    local _, itype = IsInInstance()
    if itype == "pvp" or IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
end

local function Report(chan)
    chan = chan or AutoChannel()
    local mode = MODES[DB.mode]
    if not chan then Print("no estás en grupo: elige el canal con clic derecho") return end
    if Addeline.ChatLocked() then Print("el juego no deja que los addons escriban en el chat durante la BG; compártelo al terminar") return end
    local list, total, _, readable = Load(mode)
    if not readable then Print("en combate el juego protege los números; compártelo al salir de combate") return end
    if #list == 0 then Print("no hay datos para compartir") return end
    local parts = {}
    for i = 1, math.min(10, #list) do
        local p = list[i]
        local v = p.v
        local rate = mode.rate and (Short(v / math.max(p.active, 1)) .. ", ") or ""
        parts[#parts + 1] = ("%d.%s %s (%s%d%%)"):format(i, ShortName(p.name),
            mode.count and tostring(v) or Short(v), rate, floor(v / total * 100 + 0.5))
    end
    local msgs, cur = {}, "Addeline Recount - " .. mode.name .. ":"
    for i, part in ipairs(parts) do
        local sep = (i == 1) and " " or " - "
        if #cur + #sep + #part > 250 then msgs[#msgs + 1] = cur; cur = part
        else cur = cur .. sep .. part end
    end
    msgs[#msgs + 1] = cur
    if Addeline.NeedsClick(chan) then   -- va en el mismo clic, un solo mensaje
        Addeline.Send((msgs[1]:gsub("|", "/")), chan)
        return
    end
    local start = GetTime()
    for i, m in ipairs(msgs) do
        m = m:gsub("|", "/")   -- seguridad extra
        sendQueue[#sendQueue + 1] = { at = start + (i - 1) * 1.5, msg = m, chan = chan }
    end
end

local CHANNELS = {
    { "Campo de batalla / instancia", "INSTANCE_CHAT" }, { "Banda", "RAID" }, { "Grupo", "PARTY" },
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

-- icono propio 
IconButton("Interface\\AddOns\\Addeline\\media\\reset",
    "|cffff6666Reiniciar datos|r\nBorra todo y empieza a contar de cero",
    function() StaticPopup_Show("ADDELINE_MEDIDOR_RESET") end)

-- recuperar lo borrado: menu con los ultimos 5 borrados
local function HistoryLabel(i, h)
    local top, topV, n = nil, 0, 0
    for _, pl in ipairs(h.data.dmg) do
        n = n + 1
        if pl.v > topV then top, topV = pl.name, pl.v end
    end
    local best = top and ("  |cffffd100" .. ShortName(top) .. "|r " .. Short(topV)) or ""
    return ("%d. %s  %s  (%d)%s"):format(i, h.time, h.zone, n, best)
end

local function Restore(i)
    local h = history[i]
    if not h then Print("no hay ese borrado para recuperar") return end
    if not SaveToHistory() then   -- lo que habia en la ventana tampoco se pierde
        Print("|cffff6666espera a salir de combate para recuperar|r")
        return
    end
    for k, x in ipairs(history) do if x == h then table.remove(history, k) break end end
    while #history > MAX_UNDO do table.remove(history) end
    C_DamageMeter.ResetAllCombatSessions()
    base = h.data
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
    list[#list + 1] = { text = "Cancelar", notCheckable = true, func = function() end }
    Addeline.Menu(f, list)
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
            Addeline.Menu(self, list)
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
    Addeline.Menu(titleBtn, list)
end)
titleBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText("Clic para cambiar lo que se muestra", 1, 1, 1)
    GameTooltip:Show()
end)
titleBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- cuenta regresiva del proximo mensaje programado, al lado del titulo:
-- una pastilla pequena con un punto de color y los segundos que faltan
local badge = CreateFrame("Button", nil, header, "BackdropTemplate")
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
badge:SetScript("OnClick", function()
    local C = AddelineComunicar
    if not C then return end
    if C.Pending() > 0 then C.SendPending() else C.Toggle() end
end)
badge:SetScript("OnEnter", function(self)
    local C = AddelineComunicar
    if C and C.Pending() > 0 then
        local n, chan, msg = C.Pending()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Listo para enviar a " .. chan, 1, 0.82, 0.2)
        GameTooltip:AddLine(msg, 1, 1, 1, true)
        GameTooltip:AddLine("Clic: enviarlo (el juego pide un clic en este canal)", 0.6, 0.6, 0.6)
        GameTooltip:Show()
        return
    end
    local rem, chans, text, every
    if C then rem, chans, text, every = C.Next() end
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
    local wait = C and C.Pending() or 0
    if (not rem and wait == 0) or not f:IsShown() then
        badge:Hide()
        if C then C.ShowPopup(wait > 0) end
        return
    end
    badgeFS:SetText(wait > 0 and ("Enviar (" .. wait .. ")") or BadgeTime(rem))
    badge:SetWidth(badgeFS:GetStringWidth() + 16)
    if wait > 0 or rem <= 10 then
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
    if C then C.ShowPopup(wait > 0 and not badge:IsShown()) end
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
local empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
empty:SetPoint("CENTER", 0, -8)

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
    bg:SetAllPoints(); bg:SetColorTexture(1, 1, 1, 0.07)
    local icon = r:CreateTexture(nil, "ARTWORK")
    icon:SetSize(ROW_H, ROW_H)
    icon:SetPoint("RIGHT", r, "LEFT", -1, 0)
    r.icon = icon
    local left = r:CreateFontString(nil, "OVERLAY")
    left:SetFont("Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
    left:SetPoint("LEFT", 22, 0)
    left:SetJustifyH("LEFT")
    left:SetWordWrap(false)
    local rank = r:CreateFontString(nil, "OVERLAY")
    rank:SetFont("Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
    rank:SetPoint("LEFT", 3, 0)
    r.rank = rank
    r.left = left
    local right = r:CreateFontString(nil, "OVERLAY")
    right:SetFont("Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
    right:SetPoint("RIGHT", -4, 0)
    right:SetJustifyH("RIGHT")
    -- ancho fijo: no se puede medir un texto protegido
    left:SetPoint("RIGHT", r, "RIGHT", -120, 0)
    local rate = r:CreateFontString(nil, "OVERLAY")
    rate:SetFont("Fonts\\FRIZQT__.TTF", 9, "OUTLINE")
    rate:SetTextColor(0.8, 0.8, 0.8)
    rate:SetPoint("RIGHT", -62, 0)
    r.rate = rate
    r.right = right
    r:EnableMouse(true)
    r:SetScript("OnEnter", function(self)
        local p, mode = self.player, MODES[DB.mode]
        if not p then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        local c = p.class and RAID_CLASS_COLORS[p.class]
        GameTooltip:AddLine(ShortName(p.name), c and c.r or 1, c and c.g or 1, c and c.b or 1)
        local v = p.v
        GameTooltip:AddDoubleLine(mode.name, mode.count and tostring(v) or Short(v), 1, 0.82, 0, 1, 1, 1)
        if mode.rate then
            GameTooltip:AddDoubleLine(mode.rate, Short(v / math.max(p.active, 1)), 1, 0.82, 0, 1, 1, 1)
            GameTooltip:AddDoubleLine("Tiempo activo", ("%d s"):format(p.active), 1, 0.82, 0, 1, 1, 1)
        end
        local sp = Spells(mode, p)
        if sp then
            local l = {}
            for name, amt in pairs(sp) do l[#l + 1] = { name, amt } end
            table.sort(l, function(a, b) return a[2] > b[2] end)
            if #l > 0 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine((mode.key == "taken" or mode.key == "deaths") and "Quién y con qué:" or "Por hechizo:", 0.8, 0.6, 1)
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

Refresh = function()
    dirty = false
    local mode = MODES[DB.mode]
    local list, total, top, readable = Load(mode)
    titleFS:SetText("|cffffffff" .. mode.name .. "|r")
    local maxRows = math.max(1, floor((f:GetHeight() - 28) / (ROW_H + 1)))
    if offset > math.max(0, #list - maxRows) then offset = math.max(0, #list - maxRows) end
    if #list == 0 then
        local ok = C_DamageMeter.IsDamageMeterAvailable()
        empty:SetText(not ok and "El juego no deja usar el medidor ahora"
            or not C_CVar.GetCVarBool("damageMeterEnabled") and "El medidor del juego está apagado.\nActívalo con |cffffd100/medidor activar|r"
            or "Sin datos todavía")
        empty:Show()
    else
        empty:Hide()
    end
    for i = 1, math.max(maxRows, #rows) do
        local p = list[i + offset]
        if i <= maxRows and p then
            local r = Row(i)
            local cl = readable and p.class or p.classFilename
            if cl == "" then cl = nil end
            local c = cl and RAID_CLASS_COLORS[cl]
            if c then r:SetStatusBarColor(c.r, c.g, c.b, 0.9) else r:SetStatusBarColor(0.5, 0.5, 0.5, 0.9) end
            local atlas = cl and GetClassAtlas(cl)
            if atlas then r.icon:SetAtlas(atlas); r.icon:Show() else r.icon:Hide() end
            r.rank:SetText((i + offset) .. ".")
            local me = readable and p.me or p.isLocalPlayer
            if me then r.left:SetTextColor(1, 0.82, 0) else r.left:SetTextColor(1, 1, 1) end
            if readable then
                local pct = p.v / total * 100
                r:SetMinMaxValues(0, top)
                r:SetValue(p.v)
                r.left:SetText(ShortName(p.name))
                r.rate:SetText("")
                if mode.rate then
                    r.right:SetText(("%s (%s, %.1f%%)"):format(Short(p.v), Short(p.v / math.max(p.active, 1)), pct))
                elseif mode.count then
                    r.right:SetText(("%d (%.0f%%)"):format(p.v, pct))
                else
                    r.right:SetText(("%s (%.1f%%)"):format(Short(p.v), pct))
                end
                r.player = p
            else
                -- en combate: total a la derecha y DPS/HPS al lado; sin porcentaje
                r.player = nil
                r.left:SetText(p.name)
                if mode.key == "deaths" then
                    r:SetMinMaxValues(0, 1); r:SetValue(1)
                    r.right:SetText(""); r.rate:SetText("")
                else
                    r:SetMinMaxValues(0, top)
                    r:SetValue(p.totalAmount)
                    SetSecret(r.right, p.totalAmount)
                    if mode.rate then SetSecret(r.rate, p.amountPerSecond) else r.rate:SetText("") end
                end
            end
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
local ask = CreateFrame("Frame", "AddelineMedidorAsk", UIParent, "BackdropTemplate")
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
yes:SetScript("OnClick", function()
    if ResetAll() then ask:Hide(); Print("datos reiniciados (puedes recuperarlos con el botón de flecha)") end
    Refresh()
end)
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
ev:RegisterEvent("DAMAGE_METER_COMBAT_SESSION_UPDATED")
ev:RegisterEvent("DAMAGE_METER_CURRENT_SESSION_UPDATED")
ev:RegisterEvent("DAMAGE_METER_RESET")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(self, event, ...)
    dirty = true
    if event == "PLAYER_ENTERING_WORLD" then
        local _, itype = IsInInstance()
        local isPvP = (itype == "pvp" or itype == "arena")
        if isPvP and not wasPvP and DB.askReset and HasData() then ShowAsk() end
        wasPvP = isPvP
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
    elseif cmd == "activar" then
        C_CVar.SetCVar("damageMeterEnabled", "1"); Print("medidor del juego activado"); Refresh()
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
        Print("  /adelinerecount activar - prender el medidor del juego (de ahí salen los datos)")
        Print("  /mensajes - mensajes programados a La Fonda, General, Hermandad... (/mensajes parar)")
        Print("  /adelinerecount bloquear - fijar la ventana (" .. (DB.locked and "on" or "off") .. ")")
        Print("  /adelinerecount preguntar - preguntar al entrar a BG (" .. (DB.askReset and "on" or "off") .. ")")
    end
end

end)
