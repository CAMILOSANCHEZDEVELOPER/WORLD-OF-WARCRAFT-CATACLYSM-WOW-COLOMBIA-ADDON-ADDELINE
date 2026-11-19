--[[
  Addeline Info de BG  -  by Camilo Andres Serrano Sanchez (Addeline)

  Cuando sale el aviso de "entrar al campo de batalla":
    * Dice a que mapa vas. Si te anotaste a una BG concreta, lo sabe al 100%.
      Si es aleatoria, lo estima con la lista "Quien" (/who): mira en que
      mapas de BG hay jugadores ahora mismo y cuales se estan llenando.
    * Muestra un temporizador grande con TODO el tiempo que tienes para entrar.
]]

Addeline.RegisterModule("Addeline_BGInfo", "bginfo", "Info de BG",
    "Al salir la BG: mapa probable (usando la lista Quien) y temporizador completo para entrar.", "/bgi",
function()

AddelineBGDB = AddelineBGDB or {}
local DB = AddelineBGDB
local defaults = { sound = true, locked = true, point = nil, scan = true, minimized = false }
for k, v in pairs(defaults) do if DB[k] == nil then DB[k] = v end end

local Print = function(m) DEFAULT_CHAT_FRAME:AddMessage("|cffcc66ffAddeline BG|r: " .. m) end

-- Nombres de respaldo (cliente esMX) por si la API no los da
local FALLBACK = {
    "Garganta Grito de Guerra", "Cuenca de Arathi", "Ojo de la Tormenta", "Valle de Alterac",
    "Playa de los Ancestros", "Isla de la Conquista", "La Batalla por Gilneas", "Cumbres Gemelas",
}
-- jugadores maximos por mapa (para saber si una partida ya esta llena)
local CAP = {
    ["Garganta Grito de Guerra"] = 20, ["Cumbres Gemelas"] = 20, ["La Batalla por Gilneas"] = 20,
    ["Cuenca de Arathi"] = 30, ["Ojo de la Tormenta"] = 30, ["Playa de los Ancestros"] = 30,
    ["Valle de Alterac"] = 80, ["Isla de la Conquista"] = 80,
}

local bgSet, bgList = {}, {}
local function BuildBGList()
    wipe(bgSet); wipe(bgList)
    local function add(n) if n and n ~= "" and not bgSet[n] then bgSet[n] = true; bgList[#bgList + 1] = n end end
    if GetNumBattlegroundTypes and GetBattlegroundInfo then
        for i = 1, GetNumBattlegroundTypes() do
            local name, _, _, isRandom = GetBattlegroundInfo(i)
            if name and not isRandom then add(name) end
        end
    end
    for _, n in ipairs(FALLBACK) do add(n) end
end

------------------------------------------------------------------------
-- Lista "Quien" (/who)
------------------------------------------------------------------------
local snapshots = {}      -- { t = GetTime(), counts = {mapa = n}, total = n }
local whoPending, lastWho = nil, 0

local function SendWhoQuery()
    if whoPending and GetTime() - whoPending < 8 then return end
    if FriendsFrame and FriendsFrame:IsShown() then return end   -- no molestar si tienes Social abierto
    whoPending = GetTime(); lastWho = GetTime()
    if FriendsFrame then FriendsFrame:UnregisterEvent("WHO_LIST_UPDATE") end
    SetWhoToUI(1)
    SendWho("1-90")
end

local function OnWhoList()
    if not whoPending then return end
    whoPending = nil
    local counts, total = {}, 0
    local n = GetNumWhoResults()
    for i = 1, n do
        local _, _, _, _, _, zone = GetWhoInfo(i)
        if zone and bgSet[zone] then
            counts[zone] = (counts[zone] or 0) + 1
            total = total + 1
        end
    end
    snapshots[#snapshots + 1] = { t = GetTime(), counts = counts, total = total, results = n }
    if #snapshots > 20 then table.remove(snapshots, 1) end
    SetWhoToUI(0)
    if FriendsFrame then FriendsFrame:RegisterEvent("WHO_LIST_UPDATE") end
end

-- Calcula probabilidades por mapa
local function Predict()
    local last = snapshots[#snapshots]
    if not last then return nil end
    -- comparar con una foto de hace 1-3 minutos para ver que mapa se esta llenando
    local old
    for i = #snapshots - 1, 1, -1 do
        if last.t - snapshots[i].t >= 45 then old = snapshots[i]; break end
    end
    local list, sum = {}, 0
    for _, map in ipairs(bgList) do
        local c = last.counts[map] or 0
        local d = old and (c - (old.counts[map] or 0)) or 0
        local score = 0
        if c > 0 then
            score = c + 1 + 2 * math.max(d, 0)
            if CAP[map] and c >= CAP[map] then score = score * 0.4 end   -- ya esta llena
        end
        if score > 0 then
            list[#list + 1] = { map = map, count = c, delta = d, score = score }
            sum = sum + score
        end
    end
    for _, e in ipairs(list) do e.pct = math.floor(e.score / sum * 100 + 0.5) end
    table.sort(list, function(a, b) return a.score > b.score end)
    return list, last
end

------------------------------------------------------------------------
-- Ventana (minimalista, con boton para minimizar)
------------------------------------------------------------------------
local FONT = "Fonts\\FRIZQT__.TTF"
local f = CreateFrame("Frame", "AddelineBGFrame", UIParent)
f:SetSize(250, 58)
f:SetFrameStrata("DIALOG")
f:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 },
})
f:SetBackdropColor(0.04, 0.02, 0.08, 0.85)
f:SetBackdropBorderColor(0.7, 0.4, 1, 0.9)
f:SetMovable(true); f:SetClampedToScreen(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", function(self) if not DB.locked then self:StartMoving() end end)
f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    DB.point = { p, rp, x, y }
end)
f:Hide()

local minBtn = CreateFrame("Button", nil, f)
minBtn:SetSize(14, 14)
minBtn:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
minBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(DB.minimized and "Ampliar" or "Minimizar", 1, 1, 1)
    GameTooltip:Show()
end)
minBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

local mapText = f:CreateFontString(nil, "OVERLAY")
mapText:SetFont(FONT, 12, "OUTLINE")
mapText:SetPoint("TOPLEFT", 7, -6)
mapText:SetPoint("RIGHT", minBtn, "LEFT", -4, 0)
mapText:SetJustifyH("LEFT")

local altText = f:CreateFontString(nil, "OVERLAY")
altText:SetFont(FONT, 9)
altText:SetTextColor(0.75, 0.75, 0.8)
altText:SetPoint("TOPLEFT", mapText, "BOTTOMLEFT", 0, -3)
altText:SetPoint("RIGHT", f, "RIGHT", -6, 0)
altText:SetHeight(11)
altText:SetJustifyH("LEFT")
if altText.SetWordWrap then altText:SetWordWrap(false) end

local bar = CreateFrame("StatusBar", nil, f)
bar:SetStatusBarTexture("Interface\\RaidFrame\\Raid-Bar-Hp-Fill")
local barBg = bar:CreateTexture(nil, "BACKGROUND")
barBg:SetAllPoints(); barBg:SetTexture(1, 1, 1, 0.08)
local barText = bar:CreateFontString(nil, "OVERLAY")
barText:SetFont(FONT, 10, "OUTLINE")
barText:SetPoint("CENTER")

local credit = f:CreateFontString(nil, "OVERLAY")
credit:SetFont(FONT, 8)
credit:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -2, -1)
credit:SetText("|cffcc66ffAddeline PvP|r |cff999999by Addeline|r")

local function ApplyMin()
    bar:ClearAllPoints(); minBtn:ClearAllPoints()
    if DB.minimized then
        f:SetHeight(24)
        mapText:Hide(); altText:Hide(); credit:Hide()
        minBtn:SetPoint("RIGHT", -5, 0)
        bar:SetPoint("LEFT", 5, 0)
        bar:SetPoint("RIGHT", minBtn, "LEFT", -4, 0)
        bar:SetHeight(14)
        minBtn:SetNormalTexture("Interface\\Buttons\\UI-PlusButton-Up")
        minBtn:SetPushedTexture("Interface\\Buttons\\UI-PlusButton-Down")
    else
        f:SetHeight(58)
        mapText:Show(); altText:Show(); credit:Show()
        minBtn:SetPoint("TOPRIGHT", -5, -5)
        bar:SetPoint("BOTTOMLEFT", 6, 6)
        bar:SetPoint("BOTTOMRIGHT", -6, 6)
        bar:SetHeight(12)
        minBtn:SetNormalTexture("Interface\\Buttons\\UI-MinusButton-Up")
        minBtn:SetPushedTexture("Interface\\Buttons\\UI-MinusButton-Down")
    end
end
minBtn:SetScript("OnClick", function() DB.minimized = not DB.minimized; ApplyMin() end)
ApplyMin()

local function SetDefaultPoint()
    f:ClearAllPoints()
    f:SetPoint("TOP", UIParent, "TOP", 0, -math.floor(UIParent:GetHeight() * 0.29 + 0.5))
end
local function ApplyPoint()
    f:EnableMouse(not DB.locked)
    if DB.point then
        f:ClearAllPoints(); f:SetPoint(DB.point[1], UIParent, DB.point[2], DB.point[3], DB.point[4])
    else
        SetDefaultPoint()
    end
end
ApplyPoint()

local function ColorPct(p)
    if p >= 70 then return "|cff33ff33" elseif p >= 40 then return "|cffffd100" end
    return "|cffff9966"
end

local shortLine = ""   -- texto de la version minimizada
local LABEL = "|cffd9b3ffBG:|r "

local function UpdateMapText(queueName, isArena, teamSize)
    if isArena then
        shortLine = "Arena " .. teamSize .. "c" .. teamSize
        mapText:SetText(LABEL .. "|cffffd100" .. shortLine .. "|r")
        altText:SetText("")
        return
    end
    if queueName and bgSet[queueName] then
        shortLine = queueName
        mapText:SetText(LABEL .. "|cff33ff33" .. queueName .. "|r 100%")
        altText:SetText("Te anotaste a esta BG")
        return
    end
    local list = Predict()
    if not list then
        shortLine = "Aleatoria"
        mapText:SetText(LABEL .. "Aleatoria")
        altText:SetText("Consultando la lista Quién...")
        return
    end
    if #list == 0 then
        shortLine = "Partida nueva"
        mapText:SetText(LABEL .. "Partida nueva")
        altText:SetText("No hay BG en curso: no se puede saber el mapa")
        return
    end
    local top = list[1]
    shortLine = ("%s %d%%"):format(top.map, top.pct)
    mapText:SetText(LABEL .. ColorPct(top.pct) .. top.map .. "|r " .. top.pct .. "%")
    local parts = {}
    for i = 2, math.min(3, #list) do
        parts[#parts + 1] = ("%s %d%%"):format(list[i].map, list[i].pct)
    end
    if #parts > 0 then
        altText:SetText("o: " .. table.concat(parts, ", "))
    else
        altText:SetText(("Única BG en curso (%d jugadores)"):format(top.count))
    end
end

local function SetTime(rem, total)
    bar:SetMinMaxValues(0, total)
    bar:SetValue(rem)
    if rem > 20 then bar:SetStatusBarColor(0.2, 0.85, 0.3)
    elseif rem > 10 then bar:SetStatusBarColor(1, 0.8, 0.1)
    else bar:SetStatusBarColor(1, 0.2, 0.2) end
    if DB.minimized then
        barText:SetText(("%s  -  %d s"):format(shortLine, math.ceil(rem)))
    else
        barText:SetText(("%d s para entrar"):format(math.ceil(rem)))
    end
end

------------------------------------------------------------------------
-- Logica de colas
------------------------------------------------------------------------
local active = nil          -- { index, total, startedAt, alerted = {} }
local test = nil
local acc, scanAcc = 0, 0

local function Expiration(i)
    local e = GetBattlefieldPortExpiration and GetBattlefieldPortExpiration(i) or 0
    if e and e > 300 then e = e / 1000 end   -- por si el servidor lo da en milisegundos
    return e or 0
end

local function Tick()
    local now = GetTime()
    -- si el servidor no respondio la consulta, devolver la lista Quien a la ventana Social
    if whoPending and now - whoPending > 8 then
        whoPending = nil
        SetWhoToUI(0)
        if FriendsFrame then FriendsFrame:RegisterEvent("WHO_LIST_UPDATE") end
    end
    local confirmIndex, queuedBG = nil, false
    for i = 1, (MAX_BATTLEFIELD_QUEUES or 2) do
        local status, mapName, _, _, _, teamSize = GetBattlefieldStatus(i)
        if status == "confirm" and not confirmIndex then
            confirmIndex = i
            if not active or active.index ~= i then
                local exp = Expiration(i)
                active = { index = i, total = (exp > 3 and exp) or 80, startedAt = now, alerted = {},
                           mapName = mapName, teamSize = teamSize or 0 }
                if DB.scan and (teamSize or 0) == 0 then SendWhoQuery() end   -- dato fresco
                if DB.sound then PlaySound("RaidWarning") end
            end
        elseif status == "queued" and (teamSize or 0) == 0 then
            queuedBG = true
        end
    end

    -- mientras esperas en cola, mirar la lista Quien cada 40 s
    if queuedBG and DB.scan and now - lastWho > 40 then SendWhoQuery() end

    if test then
        confirmIndex = 0
        active = test
    elseif not confirmIndex then
        active = nil
        f:Hide()
        return
    end

    local rem
    if active.index == 0 then
        rem = active.total - (now - active.startedAt)
        if rem <= 0 then test = nil; active = nil; f:Hide(); return end
    else
        rem = Expiration(active.index)
        if rem <= 0 then rem = active.total - (now - active.startedAt) end
    end
    rem = math.max(0, rem)

    UpdateMapText(active.mapName, active.teamSize > 0, active.teamSize)
    SetTime(rem, active.total)

    for _, mark in ipairs({ 20, 10 }) do
        if rem <= mark and not active.alerted[mark] then
            active.alerted[mark] = true
            if DB.sound then PlaySound("RaidWarning") end
        end
    end
    f:Show()
end

local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function(self, e)
    acc = acc + e
    if acc < 0.1 then return end
    acc = 0
    Tick()
end)

local ev = CreateFrame("Frame")
ev:RegisterEvent("WHO_LIST_UPDATE")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(self, event)
    if event == "WHO_LIST_UPDATE" then OnWhoList()
    elseif event == "PLAYER_ENTERING_WORLD" then BuildBGList() end
end)
BuildBGList()

------------------------------------------------------------------------
-- Comandos: /bgi
------------------------------------------------------------------------
local function OnOff(v) return v and "|cff33ff33on|r" or "|cffff3333off|r" end
SLASH_ADDELINEBGI1 = "/bgi"
SlashCmdList.ADDELINEBGI = function(msg)
    local cmd = strlower(msg or "")
    if cmd == "test" then
        test = { index = 0, total = 80, startedAt = GetTime(), alerted = {}, mapName = nil, teamSize = 0 }
        if DB.scan then SendWhoQuery() end
        Print("prueba de 80 s (escribe /bgi stop para cerrarla)")
    elseif cmd == "stop" then
        test = nil
    elseif cmd == "quien" then
        local list, snap = Predict()
        if not snap then Print("todavía no hay datos: se consulta la lista Quién...") SendWhoQuery() return end
        Print(("lista Quién: %d jugadores, %d en BG (hace %ds)"):format(snap.results, snap.total, GetTime() - snap.t))
        for _, e in ipairs(list) do Print(("  %s: %d jugadores (%d%%)"):format(e.map, e.count, e.pct)) end
        if snap.results >= 49 then Print("|cffffd100ojo: la lista Quién se corta en 50 jugadores|r") end
    elseif cmd == "mover" then
        DB.locked = not DB.locked; ApplyPoint()
        if not DB.locked then test = test or { index = 0, total = 120, startedAt = GetTime(), alerted = {}, teamSize = 0 } end
        Print("ventana movible " .. OnOff(not DB.locked))
    elseif cmd == "reset" then
        DB.point = nil; SetDefaultPoint(); Print("posición restablecida")
    elseif cmd == "sonido" then
        DB.sound = not DB.sound; Print("sonidos " .. OnOff(DB.sound))
    elseif cmd == "escanear" then
        DB.scan = not DB.scan; Print("usar la lista Quién para adivinar el mapa " .. OnOff(DB.scan))
    else
        Print("comandos:")
        Print("  /bgi test - ver la ventana de prueba   (/bgi stop para cerrarla)")
        Print("  /bgi quien - ver cuántos jugadores hay en cada BG ahora")
        Print("  /bgi mover - mover / bloquear la ventana    /bgi reset - volver a su lugar")
        Print("  /bgi sonido - avisos sonoros (" .. (DB.sound and "on" or "off") .. ")")
        Print("  /bgi escanear - usar la lista Quién (" .. (DB.scan and "on" or "off") .. ")")
    end
end

end)
