--[[
  Addeline Info de BG  v2.4  -  by Camilo Andres Serrano Sanchez (Addeline)

  Cuando sale el aviso de "entrar al campo de batalla" muestra a que mapa vas
  y un temporizador con TODO el tiempo para entrar.

  Como adivina el mapa (si te anotaste a una BG concreta, es 100%):
    0. TU GRUPO: si un companero de tu grupo entra primero, se ve en que mapa
       quedo (lista de banda o aviso de su addon) = 100% al instante.
    1. LISTA QUIEN: Forever solo deja consultarla con un clic tuyo. Cada clic en
       la ventana hace una consulta y afina la prediccion.
    2. CUPOS DE TU FACCION: una partida en curso a la que le faltan jugadores
       de tu faccion puede ser un "relleno". La faccion sale de la raza.
    3. PARTIDA NUEVA: todos los mapas tienen una probabilidad base, para que
       ningun mapa se quede por fuera del radar.
    4. APRENDE: guarda a que mapa entraste de verdad; los mapas que salen mas
       en el servidor pesan mas, y lleva la cuenta de cuantas veces acerto.
]]

Addeline.RegisterModule("Addeline_BGInfo", "bginfo", "Info de BG",
    "Al salir la BG: mapa probable (se actualiza en vivo) y temporizador completo para entrar.", "/bgi",
function()

AddelineBGDB = AddelineBGDB or {}
local DB = AddelineBGDB
local defaults = { sound = true, locked = true, point = nil, scan = true, minimized = false,
                   whoGap = 4, history = {}, stats = { total = 0, hits = 0 } }
for k, v in pairs(defaults) do if DB[k] == nil then DB[k] = v end end

local Print = function(m) DEFAULT_CHAT_FRAME:AddMessage("|cffcc66ffAddeline BG|r: " .. m) end

-- Nombres de respaldo (cliente esMX) por si la API no los da
local FALLBACK = {
    "Garganta Grito de Guerra", "Cuenca de Arathi", "Valle de Alterac",
}
-- jugadores por equipo en cada mapa
local TEAM = {
    ["Garganta Grito de Guerra"] = 10, ["Cumbres Gemelas"] = 10, ["La Batalla por Gilneas"] = 10,
    ["Cuenca de Arathi"] = 15, ["Ojo de la Tormenta"] = 15, ["Playa de los Ancestros"] = 15,
    ["Valle de Alterac"] = 40, ["Isla de la Conquista"] = 40,
}

local bgSet, bgList = {}, {}
local function BuildBGList()
    wipe(bgSet); wipe(bgList)
    local function add(n) if n and n ~= "" and not bgSet[n] then bgSet[n] = true; bgList[#bgList + 1] = n end end
    for i = 1, GetNumBattlegroundTypes() do
        local info = C_PvP.GetBattlegroundInfo(i)
        -- las aleatorias no tienen mapa propio
        if info and info.name and not info.isRandom then add(info.name) end
    end
    for _, n in ipairs(FALLBACK) do add(n) end
end

-- Faccion a partir de la raza que muestra la lista Quien (esMX / esES / enUS)
local ALLY  = { "human", "enan", "elfo de la noche", "elfa de la noche", "gnom", "draenei", "huargen",
                "worgen", "dwarf", "night elf" }
local HORDE = { "orc", "no-muert", "no muert", "tauren", "trol", "elfo de sangre", "elfa de sangre",
                "goblin", "undead", "blood elf" }
local function RaceFaction(race)
    if not race then return nil end
    local r = race:lower()
    for _, p in ipairs(HORDE) do if r:find(p, 1, true) then return "Horde" end end
    for _, p in ipairs(ALLY) do if r:find(p, 1, true) then return "Alliance" end end
    return nil
end
local myFaction = nil
local lastPrediction = nil     -- {top, t}: para aprender cuando entras a la BG
local lastInvite = nil         -- {t, group}: a quien avisar cuando entras

------------------------------------------------------------------------
-- Tu grupo: si un companero entra primero, ya se sabe el mapa
------------------------------------------------------------------------
local PREFIX = "ADDELINEBG"
C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
local group = {}        -- [nombre] = true (tu grupo de ANTES de entrar a la BG)
local memberZone = {}   -- [nombre] = { zone, t, src }
local inviteSet = {}    -- tu grupo en el momento del aviso (por si alguien sale del grupo al entrar)

local function CleanName(n)
    if not n or not Addeline.CanRead(n) then return end
    return n:match("^([^%-]+)") or n
end

local function RefreshGroup()
    local _, itype = IsInInstance()
    if itype == "pvp" then return end   -- dentro de la BG se conserva el grupo de antes
    wipe(group)
    local me = UnitName("player")
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            local n = CleanName(GetRaidRosterInfo(i))
            if n and n ~= me then group[n] = true end
        end
    else
        for i = 1, GetNumSubgroupMembers() do
            local n = CleanName(UnitName("party" .. i))
            if n and n ~= me then group[n] = true end
        end
    end
end

-- registro de la ultima invitacion (/bgi ultimo) para revisar que paso
local inviteLog = {}
local logStart = 0
local function Log(msg)
    if #inviteLog < 60 then
        inviteLog[#inviteLog + 1] = ("+%ds %s"):format(math.floor(GetTime() - logStart), msg)
    end
end

local function NoteMember(name, zone, src)
    name = CleanName(name)
    if not Addeline.CanRead(zone) then return end
    if name and (group[name] or inviteSet[name]) and zone and zone ~= "" then
        local old = memberZone[name]
        if next(inviteSet) and (not old or old.zone ~= zone) then Log(("%s está en %s (%s)"):format(name, zone, src)) end
        memberZone[name] = { zone = zone, t = GetTime(), src = src }
    end
end

-- en banda, la lista de la banda ya dice la zona de cada uno
local function ScanRaidZones()
    local nr = IsInRaid() and GetNumGroupMembers() or 0
    for i = 1, nr do
        local n, _, _, _, _, _, zone = GetRaidRosterInfo(i)
        NoteMember(n, zone, "banda")
    end
end

------------------------------------------------------------------------
-- Lista "Quien" (/who): cola de consultas espaciadas
------------------------------------------------------------------------
local live = {}          -- [mapa] = { total, mine, t }
local queue = {}
local pending = nil
local lastSend = 0
local truncated = false  -- la lista general se corta en 50 jugadores

local function WhoInfo(i)
    local w = C_FriendList.GetWhoInfo(i)
    if not w then return end
    return w.fullName, w.fullGuildName, w.level, w.raceStr, w.classStr, w.area
end

local function RestoreWho()
    C_FriendList.SetWhoToUi(false)
    if FriendsFrame then FriendsFrame:RegisterEvent("WHO_LIST_UPDATE") end
end

local function Enqueue(q, zone, name) queue[#queue + 1] = { q = q, zone = zone, name = name } end

-- programa una ronda de consultas si no hay nada pendiente
-- withGroup: primero preguntar por tus companeros de grupo (en que zona estan)
local nameTurn = 0
local function ScheduleRound(withGroup)
    if pending or #queue > 0 then return end
    if withGroup then
        -- companeros del momento del aviso (aunque hayan salido del grupo al entrar),
        -- por turnos, hasta 4 por ronda
        local names = {}
        for name in pairs(inviteSet) do names[#names + 1] = name end
        table.sort(names)
        for k = 1, math.min(4, #names) do
            nameTurn = nameTurn + 1
            local name = names[(nameTurn - 1) % #names + 1]
            Enqueue('n-"' .. name .. '"', nil, name)
        end
    end
    if truncated then
        for _, map in ipairs(bgList) do Enqueue('z-"' .. map .. '"', map) end
    else
        Enqueue("1-60", nil)
    end
end

local function SendNext(now, click)
    if pending then
        if now - pending.sent > 8 then pending = nil; RestoreWho() end   -- sin respuesta
        return
    end
    -- Forever solo acepta la consulta dentro de un clic
    if not click or #queue == 0 or now - lastSend < 2 then return end
    if FriendsFrame and FriendsFrame:IsShown() then return end   -- no molestar si tienes Social abierto
    pending = table.remove(queue, 1)
    pending.sent, lastSend = now, now
    if FriendsFrame then FriendsFrame:UnregisterEvent("WHO_LIST_UPDATE") end
    C_FriendList.SetWhoToUi(true)
    C_FriendList.SendWho(pending.q)
end

local function OnWhoList()
    if not pending then return end
    local item = pending
    pending = nil
    RestoreWho()
    myFaction = myFaction or UnitFactionGroup("player")
    local n, now = C_FriendList.GetNumWhoResults(), GetTime()
    for i = 1, n do   -- de paso: donde esta cada companero de grupo
        local name, _, _, _, _, zone = WhoInfo(i)
        NoteMember(name, zone, "quien")
    end
    if item.name then
        local found = false
        for i = 1, n do if CleanName((WhoInfo(i))) == item.name then found = true end end
        if not found then Log(item.name .. ": no sale en la lista Quién") end
        return
    elseif item.zone then
        local tot, mine = 0, 0
        for i = 1, n do
            local _, _, _, race, _, zone = WhoInfo(i)
            if zone == item.zone then
                tot = tot + 1
                if RaceFaction(race) == myFaction then mine = mine + 1 end
            end
        end
        live[item.zone] = { total = tot, mine = mine, t = now }
    else
        local c = {}
        for i = 1, n do
            local _, _, _, race, _, zone = WhoInfo(i)
            if zone and bgSet[zone] then
                local e = c[zone] or { total = 0, mine = 0 }
                e.total = e.total + 1
                if RaceFaction(race) == myFaction then e.mine = e.mine + 1 end
                c[zone] = e
            end
        end
        for _, map in ipairs(bgList) do
            local e = c[map] or { total = 0, mine = 0 }
            live[map] = { total = e.total, mine = e.mine, t = now }
        end
        truncated = (n >= 49)
    end
end

local function CopyLive()
    local t = {}
    for m, e in pairs(live) do t[m] = { total = e.total, mine = e.mine, t = e.t } end
    return t
end

------------------------------------------------------------------------
-- Modelo de probabilidad
------------------------------------------------------------------------
-- a = la invitacion activa (con su "baseline": la lista Quien de antes del aviso)
local function Predict(a)
    local open, totalOpen = {}, 0
    for _, m in ipairs(bgList) do
        local L = live[m]
        if L and L.total > 0 and TEAM[m] then
            local o = math.max(0, TEAM[m] - L.mine)
            open[m] = o
            totalOpen = totalOpen + o
        end
    end
    -- si hay partidas a las que les faltan jugadores de tu faccion, el relleno pesa mas
    local pBack = (totalOpen > 0) and 0.5 or 0.05
    local pNew = 1 - pBack
    local hsum = 0
    for _, m in ipairs(bgList) do hsum = hsum + (DB.history[m] or 0) + 1 end

    local list, sum = {}, 0
    for _, m in ipairs(bgList) do
        local back = (totalOpen > 0) and (open[m] or 0) / totalOpen or 0
        local new = ((DB.history[m] or 0) + 1) / hsum
        local score = pBack * back + pNew * new
        if a and a.hint and a.hint.map == m then score = score * 3 end
        local L = live[m]
        local base = a and a.baseline and a.baseline[m]
        local b = base and base.total or 0
        local enter = 0
        if a and a.baseT and L and L.t > a.baseT then
            enter = L.total - b
            if enter >= 1 then
                -- un mapa vacio que empieza a llenarse tras el aviso = partida nueva = la tuya
                score = score * (1 + ((b == 0) and 10 or 4) * math.min(enter, 10))
            end
        end
        list[#list + 1] = { map = m, score = score, enter = enter, count = L and L.total or 0,
                            open = open[m] or 0, fresh = (b == 0) }
        sum = sum + score
    end
    for _, e in ipairs(list) do e.pct = (sum > 0) and math.floor(e.score / sum * 100 + 0.5) or 0 end
    table.sort(list, function(x, y) return x.score > y.score end)
    return list
end

------------------------------------------------------------------------
-- Ventana (minimalista, con boton para minimizar)
------------------------------------------------------------------------
local FONT = "Fonts\\FRIZQT__.TTF"
local f = CreateFrame("Frame", "AddelineBGFrame", UIParent, "BackdropTemplate")
f:SetSize(270, 72)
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

local function Line(size, r, g, b)
    local fs = f:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FONT, size, size >= 12 and "OUTLINE" or "")
    if r then fs:SetTextColor(r, g, b) end
    fs:SetJustifyH("LEFT")
    fs:SetHeight(size + 2)
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local mapText = Line(12)
mapText:SetPoint("TOPLEFT", 7, -6)
mapText:SetPoint("RIGHT", minBtn, "LEFT", -4, 0)
local altText = Line(9, 0.75, 0.75, 0.8)
altText:SetPoint("TOPLEFT", mapText, "BOTTOMLEFT", 0, -2)
altText:SetPoint("RIGHT", f, "RIGHT", -6, 0)
local sigText = Line(9, 0.6, 0.85, 1)
sigText:SetPoint("TOPLEFT", altText, "BOTTOMLEFT", 0, -2)
sigText:SetPoint("RIGHT", f, "RIGHT", -6, 0)

local bar = CreateFrame("StatusBar", nil, f)
bar:SetStatusBarTexture("Interface\\RaidFrame\\Raid-Bar-Hp-Fill")
local barBg = bar:CreateTexture(nil, "BACKGROUND")
barBg:SetAllPoints(); barBg:SetColorTexture(1, 1, 1, 0.08)
local barText = bar:CreateFontString(nil, "OVERLAY")
barText:SetFont(FONT, 10, "OUTLINE")
barText:SetPoint("CENTER")

local credit = f:CreateFontString(nil, "OVERLAY")
credit:SetFont(FONT, 8, "")
credit:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -2, -1)
credit:SetText("|cffcc66ffAddeline PvP|r |cff999999by Addeline|r")

local function ApplyMin()
    bar:ClearAllPoints(); minBtn:ClearAllPoints()
    if DB.minimized then
        f:SetHeight(24)
        mapText:Hide(); altText:Hide(); sigText:Hide(); credit:Hide()
        minBtn:SetPoint("RIGHT", -5, 0)
        bar:SetPoint("LEFT", 5, 0)
        bar:SetPoint("RIGHT", minBtn, "LEFT", -4, 0)
        bar:SetHeight(14)
        minBtn:SetNormalTexture("Interface\\Buttons\\UI-PlusButton-Up")
        minBtn:SetPushedTexture("Interface\\Buttons\\UI-PlusButton-Down")
    else
        f:SetHeight(72)
        mapText:Show(); altText:Show(); sigText:Show(); credit:Show()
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
    f:EnableMouse(true)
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

local shortLine = ""
local LABEL = "|cffd9b3ffBG:|r "

local function UpdateMapText(a)
    if a.teamSize > 0 then
        shortLine = "Arena " .. a.teamSize .. "c" .. a.teamSize
        mapText:SetText(LABEL .. "|cffffd100" .. shortLine .. "|r")
        altText:SetText(""); sigText:SetText("")
        return
    end
    if a.mapName and bgSet[a.mapName] then
        shortLine = a.mapName
        mapText:SetText(LABEL .. "|cff33ff33" .. a.mapName .. "|r 100%")
        altText:SetText("Te anotaste a esta BG")
        sigText:SetText("")
        return
    end
    if a.known then
        shortLine = a.known.map
        if a.index ~= 0 then lastPrediction = { top = a.known.map, t = GetTime() } end
        mapText:SetText(LABEL .. "|cff33ff33" .. a.known.map .. "|r 100% |cff33ff33(confirmado)|r")
        altText:SetText(("|cff33ff33%s|r (de tu grupo) ya entró a esa BG"):format(a.known.who))
        local how = (a.known.src == "addon") and "Aviso del addon de tu compañero"
                 or (a.known.src == "banda") and "Visto en la lista de la banda"
                 or "Visto en la lista Quién"
        sigText:SetText(how)
        return
    end
    if not next(live) then
        shortLine = "Aleatoria"
        mapText:SetText(LABEL .. "Aleatoria")
        altText:SetText(DB.scan and "Clic aquí: buscar pistas en la lista Quién" or "")
        sigText:SetText("")
        return
    end
    local list = Predict(a)
    local top = list[1]
    if a.index ~= 0 then lastPrediction = { top = top.map, t = GetTime() } end
    local sure = (top.pct >= 80) and " |cff33ff33(casi seguro)|r" or ((top.pct < 40) and " |cffff9966(dudoso)|r" or "")
    shortLine = ("%s %d%%"):format(top.map, top.pct)
    mapText:SetText(LABEL .. ColorPct(top.pct) .. top.map .. "|r " .. top.pct .. "%" .. sure)
    local parts = {}
    for i = 2, math.min(4, #list) do
        if list[i].pct >= 1 then parts[#parts + 1] = ("%s %d%%"):format(list[i].map, list[i].pct) end
    end
    altText:SetText(#parts > 0 and ("o: " .. table.concat(parts, ", ")) or "")
    -- por que: la senal principal del primer mapa
    local why
    if top.enter >= 1 then
        why = ("|cff33ff33+%d jugadores entrando desde que salió tu BG|r"):format(top.enter)
        if top.fresh then why = why .. " (partida nueva)" end
    elseif top.open > 0 then
        why = ("Partida en curso: le faltan %d de tu facción"):format(top.open)
    else
        why = "Partida nueva: esperando a que alguien entre..."
    end
    if a.hint and a.hint.map == top.map then
        why = ("%s (de tu grupo) está en ese mapa, pero ya estaba antes"):format(a.hint.who)
    elseif a.members and next(a.members) then
        local c = 0
        for _ in pairs(a.members) do c = c + 1 end
        why = why .. (" |cff999999· vigilando a %d de tu grupo|r"):format(c)
    end
    if pending then why = why .. " |cff999999*|r" elseif DB.scan then why = why .. " |cff999999· clic: actualizar|r" end
    sigText:SetText(why)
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
local active = nil
local test = nil
local acc = 0

-- la lista Quien sirve de "foto previa" solo si es reciente
local function LiveIsFresh()
    local newest = 0
    for _, e in pairs(live) do if e.t > newest then newest = e.t end end
    return newest > 0 and GetTime() - newest < 90
end

local function Expiration(i)
    local e = GetBattlefieldPortExpiration and GetBattlefieldPortExpiration(i) or 0
    if e and e > 300 then e = e / 1000 end   -- por si el servidor lo da en milisegundos
    return e or 0
end

local function NewInvite(index, mapName, teamSize, total)
    local now = GetTime()
    local a = { index = index, total = total, startedAt = now, alerted = {},
                mapName = mapName, teamSize = teamSize or 0 }
    -- foto de la lista Quien de ANTES del aviso (si es reciente)
    if LiveIsFresh() then
        a.baseline = CopyLive()
        a.baseT = now
    end
    -- tu grupo en el momento del aviso
    RefreshGroup()
    a.preZone = {}
    local g = {}
    wipe(inviteSet)
    a.members = {}
    for name in pairs(group) do
        g[#g + 1] = name
        inviteSet[name] = true
        a.members[name] = true
        local mz = memberZone[name]
        if mz and now - mz.t < 120 then a.preZone[name] = mz.zone end
    end
    if index ~= 0 then
        lastInvite = { t = now, group = g }
        wipe(inviteLog); logStart = now
        Log(("aviso de BG. Tu grupo: %s"):format(#g > 0 and table.concat(g, ", ") or "(sin grupo)"))
    end
    return a
end

-- un companero de grupo aparece en una BG despues del aviso = ese es tu mapa.
-- Si varios dicen cosas distintas gana el mapa con mas companeros; uno que ya
-- estaba en ese mismo mapa antes del aviso (p.ej. venian de esa BG) cuenta menos.
local function CheckKnown(a)
    if a.known or a.teamSize > 0 or not a.members then return end
    local votes, who, src = {}, {}, {}
    for name in pairs(a.members) do
        local mz = memberZone[name]
        if mz and bgSet[mz.zone] and mz.t >= a.startedAt - 1 then
            local w = (a.preZone[name] == mz.zone) and 0.5 or 1
            if mz.src == "addon" then w = w + 1 end   -- su addon lo dice al entrar: seguro
            votes[mz.zone] = (votes[mz.zone] or 0) + w
            who[mz.zone] = who[mz.zone] or name
            src[mz.zone] = src[mz.zone] or mz.src
        end
    end
    local best, bv = nil, 0
    for m, v in pairs(votes) do if v > bv then best, bv = m, v end end
    if best and bv < 1 then
        -- solo alguien que ya estaba en ese mapa antes del aviso: pista, no certeza
        if not a.hint or a.hint.map ~= best then
            a.hint = { map = best, who = who[best] }
            Log(("pista (no seguro): %s sigue/esta en %s"):format(who[best], best))
        end
    elseif best then
        a.known = { map = best, who = who[best], src = src[best] }
        Log(("CONFIRMADO: %s (por %s, %s)"):format(best, who[best], src[best]))
        if DB.sound then PlaySound(SOUNDKIT.READY_CHECK) end
    end
end

local function Tick(e)
    local now = GetTime()
    SendNext(now)

    local confirmIndex = nil
    for i = 1, GetMaxBattlefieldID() do
        local status, mapName, teamSize, _, _, queueType = GetBattlefieldStatus(i)
        if not (queueType and queueType:find("ARENA")) then teamSize = 0 end
        if status == "confirm" and not confirmIndex then
            confirmIndex = i
            if not active or active.index ~= i then
                local exp = Expiration(i)
                active = NewInvite(i, mapName, teamSize, (exp > 3 and exp) or 80)
                if DB.sound then PlaySound(SOUNDKIT.RAID_WARNING) end
            end
        end
    end

    local openInvite = active and active.teamSize == 0 and not active.known
                       and not (active.mapName and bgSet[active.mapName])
    if openInvite then
        ScanRaidZones()
        CheckKnown(active)
    end
    if test then
        active = test
    elseif not confirmIndex then
        active = nil
        f:Hide()
        return
    end

    -- si no habia foto previa, la primera lectura despues del aviso sirve de base
    if not active.baseline and LiveIsFresh() then
        active.baseline = CopyLive()
        active.baseT = now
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

    UpdateMapText(active)
    SetTime(rem, active.total)

    for _, mark in ipairs({ 20, 10 }) do
        if rem <= mark and not active.alerted[mark] then
            active.alerted[mark] = true
            if DB.sound then PlaySound(SOUNDKIT.RAID_WARNING) end
        end
    end
    f:Show()
end

-- clic en la ventana: una consulta a la lista Quien
f:SetScript("OnMouseUp", function(self, button)
    if button ~= "LeftButton" or not DB.scan or not active or active.known or active.teamSize > 0 then return end
    ScheduleRound(active.index ~= 0)
    SendNext(GetTime(), true)
end)

local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function(self, e)
    acc = acc + e
    if acc < 0.1 then return end
    Tick(acc)
    acc = 0
end)

-- Aprender: al entrar a la BG se guarda el mapa real
local function Learn()
    local _, itype = IsInInstance()
    if itype ~= "pvp" then return end
    local zone = GetRealZoneText()
    if not zone or not bgSet[zone] then return end
    -- avisar a tu grupo de antes (los que tengan el addon lo ven al instante)
    if lastInvite and GetTime() - lastInvite.t < 300 and not Addeline.ChatLocked() then
        for _, name in ipairs(lastInvite.group) do
            C_ChatInfo.SendAddonMessage(PREFIX, "IN:" .. zone, "WHISPER", name)
        end
        lastInvite = nil
    end
    if #inviteLog > 0 and GetTime() - logStart < 300 then Log("entraste a: " .. zone) end
    DB.history[zone] = (DB.history[zone] or 0) + 1
    if lastPrediction and GetTime() - lastPrediction.t < 300 then
        DB.stats.total = DB.stats.total + 1
        if lastPrediction.top == zone then
            DB.stats.hits = DB.stats.hits + 1
            Print(("acerté el mapa: |cff33ff33%s|r (%d de %d)"):format(zone, DB.stats.hits, DB.stats.total))
        else
            Print(("dije %s pero era |cffffd100%s|r. Lo tengo en cuenta. (%d de %d)"):format(
                lastPrediction.top, zone, DB.stats.hits, DB.stats.total))
        end
    end
    lastPrediction = nil
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("WHO_LIST_UPDATE")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("CHAT_MSG_ADDON")
ev:SetScript("OnEvent", function(self, event, prefix, msg, channel, sender)
    if event == "WHO_LIST_UPDATE" then
        OnWhoList()
    elseif event == "GROUP_ROSTER_UPDATE" then
        RefreshGroup()
    elseif event == "CHAT_MSG_ADDON" then
        if not (Addeline.CanRead(prefix) and Addeline.CanRead(msg)) or prefix ~= PREFIX or not msg then return end
        local map = msg:match("^IN:(.+)$")
        if map and bgSet[map] then NoteMember(sender, map, "addon") end
    else
        myFaction = UnitFactionGroup("player")
        BuildBGList()
        Learn()
        RefreshGroup()
    end
end)
BuildBGList()
RefreshGroup()

------------------------------------------------------------------------
-- Comandos: /bgi
------------------------------------------------------------------------
local function OnOff(v) return v and "|cff33ff33on|r" or "|cffff3333off|r" end
SLASH_ADDELINEBGI1 = "/bgi"
SlashCmdList.ADDELINEBGI = function(msg)
    local cmd = strlower(msg or "")
    if cmd == "test" then
        test = { index = 0, total = 80, startedAt = GetTime(), alerted = {}, teamSize = 0 }
        if next(live) then test.baseline = CopyLive(); test.baseT = GetTime() end
        ScheduleRound(); SendNext(GetTime(), true)
        Print("prueba de 80 s con datos reales de la lista Quién (/bgi stop para cerrarla)")
    elseif cmd == "stop" then
        test = nil
    elseif cmd == "quien" then
        if not next(live) then Print("consultando la lista Quién; escribe /bgi quien otra vez en unos segundos") ScheduleRound(); SendNext(GetTime(), true) return end
        Print("jugadores por mapa (de tu facción / total):")
        for _, m in ipairs(bgList) do
            local L = live[m]
            if L and L.total > 0 then
                Print(("  %s: %d / %d  (hace %ds)"):format(m, L.mine, L.total, GetTime() - L.t))
            end
        end
        if truncated then Print("|cffffd100la lista Quién se corta en 50: se consulta mapa por mapa|r") end
    elseif cmd == "ultimo" or cmd == "último" then
        if #inviteLog == 0 then Print("todavía no ha salido ninguna BG en esta sesión") return end
        Print("qué vio el addon en el último aviso de BG:")
        for _, l in ipairs(inviteLog) do Print("  " .. l) end
    elseif cmd == "stats" then
        local s = DB.stats
        Print(("aciertos: %d de %d%s"):format(s.hits, s.total,
            s.total > 0 and (" (" .. math.floor(s.hits / s.total * 100 + 0.5) .. "%)") or ""))
        Print("mapas que te han salido:")
        for _, m in ipairs(bgList) do
            if (DB.history[m] or 0) > 0 then Print(("  %s: %d"):format(m, DB.history[m])) end
        end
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
        Print("  /bgi test - ventana de prueba con datos reales   (/bgi stop para cerrarla)")
        Print("  /bgi quien - jugadores en cada BG ahora (de tu facción / total)")
        Print("  /bgi stats - aciertos y mapas que más te salen")
        Print("  /bgi ultimo - qué vio el addon en el último aviso (tu grupo, mapas)")
        Print("  /bgi mover - mover / fijar la ventana    /bgi reset - volver a su lugar")
        Print("  /bgi sonido - avisos sonoros (" .. (DB.sound and "on" or "off") .. ")")
        Print("  /bgi escanear - usar la lista Quién (" .. (DB.scan and "on" or "off") .. ")")
    end
end

end)
