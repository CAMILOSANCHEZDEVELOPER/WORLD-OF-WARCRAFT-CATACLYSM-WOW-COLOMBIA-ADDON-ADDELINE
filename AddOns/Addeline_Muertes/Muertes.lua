--[[
  Addeline Registro de muertes  -  by Camilo Andres Serrano Sanchez (Addeline)

  Panel de muertes en pantalla (estilo "kill feed"): cada muerte sale en su
  propio recuadro y se desvanece sola.

     [calavera] Asesino [icono del hechizo] Victima  45.2k!

  Borde VERDE  = cayo un enemigo        Borde ROJO = cayo un aliado
  Borde DORADO = la kill es tuya        Icono de MAPA = pelea lejos de ti

  Alcance (/muertes cerca  o  /muertes mapa):
    cerca -> solo las que ve tu registro de combate (unos 50 m)
    mapa  -> ademas las de todo el mapa, usando el marcador de la BG
             (de esas no se sabe el hechizo y a veces tampoco el asesino)
]]

Addeline.RegisterModule("Addeline_Muertes", "muertes", "Registro de muertes",
    "Panel en pantalla con cada muerte de la BG: quién mató a quién y con qué.", "/muertes",
function()

AddelineKillDB = AddelineKillDB or {}
local DB = AddelineKillDB
local defaults = { onlyPvP = true, onlyEnemies = false, scope = "mapa", chat = false,
                   maxRows = 6, showTime = 10, locked = true, point = nil }
for k, v in pairs(defaults) do if DB[k] == nil then DB[k] = v end end

local band = bit.band
local TYPE_PLAYER = COMBATLOG_OBJECT_TYPE_PLAYER
local TYPE_PETLIKE = COMBATLOG_OBJECT_TYPE_PET + COMBATLOG_OBJECT_TYPE_GUARDIAN
local HOSTILE = COMBATLOG_OBJECT_REACTION_HOSTILE
local FONT = "Fonts\\FRIZQT__.TTF"
local SKULL = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
local ICON_MELEE = "Interface\\Icons\\Ability_MeleeDamage"
local ICON_MAP = "Interface\\Icons\\INV_Misc_Map_01"
local ICON_UNKNOWN = "Interface\\Icons\\INV_Misc_QuestionMark"
local ROW_H = 20

-- muertes sin asesino directo (caida, lava, ahogado...)
local ENV = {
    FALLING  = { "caída",   "Interface\\Icons\\Spell_Magic_FeatherFall" },
    LAVA     = { "lava",    "Interface\\Icons\\Spell_Fire_Fire" },
    FIRE     = { "fuego",   "Interface\\Icons\\Spell_Fire_Fire" },
    DROWNING = { "ahogado", "Interface\\Icons\\Spell_Shadow_DemonBreath" },
    SLIME    = { "ácido",   "Interface\\Icons\\Spell_Nature_Acid_01" },
    FATIGUE  = { "fatiga",  ICON_UNKNOWN },
}

local playerGUID = UnitGUID("player")
local playerName = UnitName("player")
local lastHit = {}       -- [guid victima] = ultimo golpe recibido
local lastPlayer = {}    -- [guid victima] = ultimo jugador (o mascota) que le pego
local pending = {}       -- [nombre victima] = recuadro sin asesino; lo completa el marcador
local recentNear = {}    -- [nombre victima] = momento (para no repetir con el marcador)
local recentKillers = {} -- [nombre asesino] = momento (su golpe de gracia ya se mostro)
local inPvP = false

local function StripName(n) return n and (n:gsub("%-.*$", "")) or "?" end

local function Short(n)
    n = n or 0
    if n >= 1e6 then return ("%.2fM"):format(n / 1e6) end
    if n >= 1e4 then return ("%.1fk"):format(n / 1e3) end
    return tostring(math.floor(n + 0.5))
end

local function ClassHex(class)
    local c = class and RAID_CLASS_COLORS[class]
    if not c then return "ffffffff" end
    return ("ff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255)
end

-- nombre corto de cada clase para ponerlo antes del jugador: [Mago] Magote
local CLASS_TAG = {
    WARRIOR = "Guerrero", PALADIN = "Paladín", HUNTER = "Cazador", ROGUE = "Pícaro",
    PRIEST = "Sacerdote", DEATHKNIGHT = "DK", SHAMAN = "Chamán", MAGE = "Mago",
    WARLOCK = "Brujo", DRUID = "Druida",
}

-- "[Clase] Nombre" con todo en el color de la clase
local function Who(name, class)
    local hex = ClassHex(class)
    local tag = class and CLASS_TAG[class]
    tag = tag and ("|c" .. hex .. "[" .. tag .. "]|r ") or ""
    return tag .. "|c" .. hex .. StripName(name) .. "|r"
end

local function ClassOfGUID(guid)
    local ok, _, eng = pcall(GetPlayerInfoByGUID, guid)
    return ok and eng or nil
end

-- a veces el registro de combate trae el GUID del atacante pero no su nombre
local function NameOfGUID(guid)
    if not guid or guid == "" then return end
    local ok, _, eng, _, _, _, name = pcall(GetPlayerInfoByGUID, guid)
    if ok and name and name ~= "" then return name, eng end
end

------------------------------------------------------------------------
-- Panel en pantalla
------------------------------------------------------------------------
local anchor = CreateFrame("Frame", "AddelineKillFeed", UIParent)
anchor:SetSize(260, ROW_H)
anchor:SetMovable(true); anchor:SetClampedToScreen(true)
anchor:RegisterForDrag("LeftButton")
anchor:SetScript("OnDragStart", function(self) if not DB.locked then self:StartMoving() end end)
anchor:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    DB.point = { p, rp, x, y }
end)
local anchorBg = anchor:CreateTexture(nil, "BACKGROUND")
anchorBg:SetAllPoints(); anchorBg:SetTexture(0.7, 0.4, 1, 0.35)
local anchorText = anchor:CreateFontString(nil, "OVERLAY")
anchorText:SetFont(FONT, 10, "OUTLINE"); anchorText:SetPoint("CENTER")
anchorText:SetText("Arrastra aquí - /muertes mover para fijar")

local function ApplyAnchor()
    anchor:ClearAllPoints()
    if DB.point then
        anchor:SetPoint(DB.point[1], UIParent, DB.point[2], DB.point[3], DB.point[4])
    else
        anchor:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -230, -math.floor(UIParent:GetHeight() * 0.36))
    end
    anchor:EnableMouse(not DB.locked)
    if DB.locked then anchorBg:Hide(); anchorText:Hide() else anchorBg:Show(); anchorText:Show() end
end
ApplyAnchor()

local rows = {}          -- filas visibles, la mas nueva primero
local pool = {}

local function NewRow()
    local r = table.remove(pool)
    if r then return r end
    r = CreateFrame("Frame", nil, UIParent)
    r:SetHeight(ROW_H)
    r:SetFrameStrata("MEDIUM")
    r:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    r:SetBackdropColor(0.03, 0.02, 0.06, 0.82)
    r.skull = r:CreateTexture(nil, "ARTWORK")
    r.skull:SetSize(14, 14); r.skull:SetTexture(SKULL)
    r.skull:SetPoint("LEFT", 4, 0)
    r.killer = r:CreateFontString(nil, "OVERLAY")
    r.killer:SetFont(FONT, 11, "OUTLINE")
    r.killer:SetPoint("LEFT", r.skull, "RIGHT", 4, 0)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.icon:SetPoint("LEFT", r.killer, "RIGHT", 5, 0)
    r.victim = r:CreateFontString(nil, "OVERLAY")
    r.victim:SetFont(FONT, 11, "OUTLINE")
    r.victim:SetPoint("LEFT", r.icon, "RIGHT", 5, 0)
    r.extra = r:CreateFontString(nil, "OVERLAY")
    r.extra:SetFont(FONT, 9, "OUTLINE")
    r.extra:SetPoint("LEFT", r.victim, "RIGHT", 5, 0)
    return r
end

local function Layout()
    for i, r in ipairs(rows) do
        r:ClearAllPoints()
        r:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", 0, -(i - 1) * (ROW_H + 3))
    end
end

local function Resize(r)
    r:SetWidth(4 + 14 + 4 + r.killer:GetStringWidth() + 5 + 16 + 5 + r.victim:GetStringWidth()
               + 5 + r.extra:GetStringWidth() + 6)
end

local function SetKiller(r, killer, class, mine)
    if mine then
        r.killer:SetText("|cffffd100TÚ|r")
        r:SetBackdropBorderColor(1, 0.82, 0, 1)
    elseif killer then
        r.killer:SetText(Who(killer, class))
    else
        r.killer:SetText("|cff999999?|r")
    end
end

-- k = { killer, killerClass, victim, victimClass, icon, amount, crit, mine, enemyDied, far, note }
local function AddRow(k)
    local r = NewRow()
    if k.mine then r:SetBackdropBorderColor(1, 0.82, 0, 1)
    elseif k.enemyDied then r:SetBackdropBorderColor(0.2, 0.9, 0.3, 0.9)
    else r:SetBackdropBorderColor(1, 0.25, 0.25, 0.9) end
    SetKiller(r, k.killer, k.killerClass, k.mine)
    r.victim:SetText(Who(k.victim, k.victimClass))
    r.icon:SetTexture(k.icon or ICON_UNKNOWN)
    local extra = ""
    if k.amount then extra = "|cffaaaaaa" .. Short(k.amount) .. "|r" end
    if k.crit then extra = extra .. "|cffff3333!|r" end
    if k.far then extra = "|cff999999lejos|r" end
    if k.note then extra = extra .. " |cff999999" .. k.note .. "|r" end
    r.extra:SetText(extra)
    Resize(r)
    r.born = GetTime()
    r:SetAlpha(1)
    r:Show()
    table.insert(rows, 1, r)
    while #rows > DB.maxRows do
        local old = table.remove(rows)
        old:Hide(); pool[#pool + 1] = old
    end
    Layout()

    if DB.chat then
        local verb = k.mine and "|cffffd100mataste a|r" or (k.enemyDied and "|cff33ff33mató a|r" or "|cffff4444mató a|r")
        DEFAULT_CHAT_FRAME:AddMessage(("|T%s:13|t %s %s %s"):format(SKULL, r.killer:GetText(), verb, r.victim:GetText()))
    end
    return r
end

local fader = CreateFrame("Frame")
fader:SetScript("OnUpdate", function()
    local now, changed = GetTime(), false
    for i = #rows, 1, -1 do
        local r = rows[i]
        local age = now - r.born
        if age > DB.showTime + 1 then
            r:Hide(); table.remove(rows, i); pool[#pool + 1] = r; changed = true
        elseif age > DB.showTime then
            r:SetAlpha(1 - (age - DB.showTime))
        end
    end
    if changed then Layout() end
end)

------------------------------------------------------------------------
-- Muertes cercanas (registro de combate)
------------------------------------------------------------------------
local DMG = { SPELL_DAMAGE = true, SPELL_PERIODIC_DAMAGE = true, RANGE_DAMAGE = true,
              DAMAGE_SHIELD = true, DAMAGE_SPLIT = true }

local function OnCLEU(...)
    local _, ev, _, sG, sN, sF, _, dG, dN, dF = ...
    if not dF or band(dF, TYPE_PLAYER) == 0 then return end

    local amount, overkill, icon, crit, env
    if ev == "SWING_DAMAGE" then
        local a, o, _, _, _, _, c = select(12, ...)
        amount, overkill, icon, crit = a, o, ICON_MELEE, c
    elseif DMG[ev] then
        local id, _, _, a, o, _, _, _, _, c = select(12, ...)
        amount, overkill, crit = a, o, c
        icon = id and select(3, GetSpellInfo(id)) or ICON_UNKNOWN
    elseif ev == "ENVIRONMENTAL_DAMAGE" then
        local t, a, o = select(12, ...)
        local e = ENV[t]
        amount, overkill, icon, env = a, o, e and e[2] or ICON_UNKNOWN, e and e[1] or "entorno"
    end
    if amount then
        local prev = lastHit[dG]
        local now = GetTime()
        -- el golpe con exceso de dano (overkill) es el final; otro golpe no lo pisa
        if not (prev and prev.overkill and prev.overkill > 0 and now - prev.t < 1) then
            lastHit[dG] = { t = now, sG = sG, sN = sN, sF = sF or 0, icon = icon,
                            amount = amount, overkill = overkill, crit = crit, env = env }
        end
        -- el ultimo jugador que le pego: sirve si muere por caida, lava, etc.
        if sG and sG ~= dG and sF and band(sF, TYPE_PLAYER + TYPE_PETLIKE) > 0 then
            lastPlayer[dG] = { t = now, sG = sG, sN = sN, sF = sF }
        end
        return
    end

    if ev == "UNIT_DIED" then
        local h, lp = lastHit[dG], lastPlayer[dG]
        lastHit[dG], lastPlayer[dG] = nil, nil
        if DB.onlyPvP and not inPvP then return end
        local enemyDied = band(dF, HOSTILE) > 0
        if DB.onlyEnemies and not enemyDied then return end
        local now = GetTime()
        recentNear[StripName(dN)] = now
        local k = { victim = dN, victimClass = ClassOfGUID(dG), enemyDied = enemyDied }
        if h and now - h.t <= 5 then
            k.icon, k.amount, k.crit, k.note = h.icon, h.amount, h.crit, h.env
            local name, class = h.sN, nil
            if not name and not h.env then name, class = NameOfGUID(h.sG) end
            if name and not h.env then
                k.mine = (h.sG == playerGUID)
                k.killer = name
                if band(h.sF, TYPE_PLAYER) > 0 then k.killerClass = class or ClassOfGUID(h.sG)
                elseif band(h.sF, TYPE_PETLIKE) > 0 then k.killer = StripName(name) .. " (mascota)" end
            end
        end
        -- sin asesino directo: el ultimo jugador que le pego en los ultimos 10 s
        if not k.killer and lp and now - lp.t <= 10 then
            local name, class = lp.sN, nil
            if not name then name, class = NameOfGUID(lp.sG) end
            if name then
                k.mine = (lp.sG == playerGUID)
                k.killer = name
                if band(lp.sF, TYPE_PLAYER) > 0 then k.killerClass = class or ClassOfGUID(lp.sG)
                else k.killer = StripName(name) .. " (mascota)" end
                if not k.note then k.note = "último golpe" end
            end
        end
        if k.killer then recentKillers[StripName(k.killer)] = now end
        local r = AddRow(k)
        -- aun sin asesino: el marcador de la BG dira quien sumo el golpe de gracia
        if not k.killer and inPvP then
            pending[StripName(dN)] = { r = r, born = r.born, t = now }
        end
    end
end

------------------------------------------------------------------------
-- Muertes de todo el mapa (marcador de la BG)
------------------------------------------------------------------------
local prevScore = {}
local seeded = false
local scoreTimer = 0

local function ScanScore()
    local myFaction = GetBattlefieldArenaFaction and GetBattlefieldArenaFaction()
    local now = GetTime()
    local deaths, kbs = {}, {}
    for i = 1, GetNumBattlefieldScores() do
        local name, kb, _, dead, _, faction, _, _, classToken = GetBattlefieldScore(i)
        if name then
            local p = prevScore[name]
            if p and seeded then
                if (dead or 0) > p.dead then deaths[#deaths + 1] = { name = name, faction = faction, class = classToken } end
                local rk = recentKillers[StripName(name)]
                if (kb or 0) > p.kb and not (rk and now - rk < 10) then
                    kbs[#kbs + 1] = { name = name, faction = faction, class = classToken }
                end
            end
            prevScore[name] = { kb = kb or 0, dead = dead or 0 }
        end
    end
    seeded = true

    -- si en este intervalo solo un rival hizo golpe de gracia, fue el
    local function OnlyKiller(faction)
        local cand, idx = nil, nil
        for j, kv in ipairs(kbs) do
            if kv.faction ~= faction then
                if cand then return end
                cand, idx = kv, j
            end
        end
        return cand, idx
    end

    -- recuadros cercanos que quedaron con "?": completar con el marcador
    for _, v in ipairs(deaths) do
        local short = StripName(v.name)
        local p = pending[short]
        if p then
            pending[short] = nil
            local cand, idx = OnlyKiller(v.faction)
            if cand and p.r.born == p.born and p.r:IsShown() then
                SetKiller(p.r, cand.name, cand.class, StripName(cand.name) == playerName)
                Resize(p.r)
                table.remove(kbs, idx)
            end
        end
    end
    for name, p in pairs(pending) do
        if now - p.t > 15 then pending[name] = nil end
    end

    if DB.scope ~= "mapa" then return end
    for _, v in ipairs(deaths) do
        local short = StripName(v.name)
        local near = recentNear[short]
        if not (near and now - near < 10) then
            local enemyDied = (myFaction ~= nil and v.faction ~= myFaction)
            if not (DB.onlyEnemies and not enemyDied) then
                local cand, idx = OnlyKiller(v.faction)
                local k = { victim = v.name, victimClass = v.class, enemyDied = enemyDied, far = true, icon = ICON_MAP }
                if cand then
                    k.killer, k.killerClass = cand.name, cand.class
                    k.mine = (StripName(cand.name) == playerName)
                    table.remove(kbs, idx)
                end
                AddRow(k)
            end
        end
    end
end

local poll = CreateFrame("Frame")
poll:SetScript("OnUpdate", function(self, e)
    if not inPvP then return end
    scoreTimer = scoreTimer + e
    if scoreTimer >= 3 then
        scoreTimer = 0
        RequestBattlefieldScoreData()
    end
end)

------------------------------------------------------------------------
-- Eventos
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("UPDATE_BATTLEFIELD_SCORE")
ev:SetScript("OnEvent", function(self, event, ...)
    if event == "COMBAT_LOG_EVENT_UNFILTERED" then
        OnCLEU(...)
    elseif event == "UPDATE_BATTLEFIELD_SCORE" then
        if inPvP then ScanScore() end
    else
        playerGUID = UnitGUID("player")
        playerName = UnitName("player")
        local _, itype = IsInInstance()
        inPvP = (itype == "pvp" or itype == "arena")
        wipe(lastHit); wipe(lastPlayer); wipe(pending); wipe(recentNear); wipe(recentKillers); wipe(prevScore)
        seeded = false
    end
end)

------------------------------------------------------------------------
-- Comandos: /muertes
------------------------------------------------------------------------
local function OnOff(v) return v and "|cff33ff33on|r" or "|cffff3333off|r" end
local function Say(m) DEFAULT_CHAT_FRAME:AddMessage("|cffcc66ffAddeline Muertes|r: " .. m) end
SLASH_ADDELINEMUERTES1 = "/muertes"
SlashCmdList.ADDELINEMUERTES = function(msg)
    local cmd, arg = strsplit(" ", strlower(msg or ""))
    if cmd == "test" then
        AddRow({ killer = "Magote", killerClass = "MAGE", victim = "Escarcha", victimClass = "DEATHKNIGHT",
                 icon = "Interface\\Icons\\Spell_Fire_FireBolt02", amount = 45200, crit = true, enemyDied = true })
        AddRow({ killer = "Flechita", killerClass = "HUNTER", victim = "Addeline", victimClass = "SHAMAN",
                 icon = "Interface\\Icons\\Ability_Hunter_SniperShot", amount = 38100, enemyDied = false })
        AddRow({ mine = true, victim = "Sombrita", victimClass = "ROGUE",
                 icon = "Interface\\Icons\\Spell_Shaman_LavaBurst", amount = 41700, crit = true, enemyDied = true })
        AddRow({ killer = "Luminoso", killerClass = "PRIEST", victim = "Hachazo", victimClass = "WARRIOR",
                 icon = ICON_MAP, far = true, enemyDied = true })
        AddRow({ killer = "Magote", killerClass = "MAGE", victim = "Guerrerote", victimClass = "WARRIOR",
                 icon = ENV.FALLING[2], amount = 100100, note = "caída", enemyDied = true })
    elseif cmd == "cerca" then
        DB.scope = "cerca"; Say("solo muertes cerca de ti (registro de combate)")
    elseif cmd == "mapa" then
        DB.scope = "mapa"; Say("muertes de todo el mapa (las lejanas salen con el icono de mapa)")
    elseif cmd == "enemigos" then
        DB.onlyEnemies = not DB.onlyEnemies; Say("solo muertes de enemigos " .. OnOff(DB.onlyEnemies))
    elseif cmd == "chat" then
        DB.chat = not DB.chat; Say("copiar también al chat " .. OnOff(DB.chat))
    elseif cmd == "mover" then
        DB.locked = not DB.locked; ApplyAnchor(); Say("panel movible " .. OnOff(not DB.locked))
    elseif cmd == "reset" then
        DB.point = nil; ApplyAnchor(); Say("posición restablecida")
    elseif cmd == "filas" then
        local n = tonumber(arg); if n and n >= 1 and n <= 15 then DB.maxRows = n end
        Say("máximo de recuadros: " .. DB.maxRows)
    elseif cmd == "tiempo" then
        local n = tonumber(arg); if n and n >= 3 and n <= 60 then DB.showTime = n end
        Say("cada recuadro dura " .. DB.showTime .. " s")
    else
        Say("comandos:")
        Say("  /muertes test - ver ejemplos en pantalla")
        Say("  /muertes cerca | mapa - alcance (ahora: " .. DB.scope .. ")")
        Say("  /muertes enemigos - solo cuando cae un enemigo (" .. (DB.onlyEnemies and "on" or "off") .. ")")
        Say("  /muertes mover - mover / fijar el panel     /muertes reset - volver a su lugar")
        Say("  /muertes filas 6 - cuántos recuadros     /muertes tiempo 10 - segundos que duran")
        Say("  /muertes chat - copiar también al chat (" .. (DB.chat and "on" or "off") .. ")")
    end
end

end)
