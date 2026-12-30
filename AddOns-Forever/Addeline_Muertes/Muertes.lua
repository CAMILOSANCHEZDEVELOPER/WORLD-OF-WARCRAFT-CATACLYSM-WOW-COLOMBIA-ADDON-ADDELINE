--[[
  Addeline Registro de muertes  -  by Camilo Andres Serrano Sanchez (Addeline)

  Panel de muertes en pantalla (estilo "kill feed"): cada muerte sale en su
  propio recuadro y se desvanece sola.

     [calavera] Asesino [icono del hechizo] Victima  45.2k!

  Borde VERDE  = cayo un enemigo        Borde ROJO = cayo un aliado
  Borde DORADO = la kill es tuya        Icono de MAPA = pelea lejos de ti

  De donde salen (Forever no da el registro de combate a los addons):
    - Tu grupo o banda: resumen de muerte del juego (quien, con que y cuanto).
    - Enemigos cercanos: el juego avisa quien murio y si lo mato tu grupo, pero
      no con que hechizo.
    - El marcador de la BG esta protegido durante la partida; si el juego deja
      leerlo, tambien se usa para las muertes lejanas.
]]

Addeline.RegisterModule("Addeline_Muertes", "muertes", "Registro de muertes",
    "Panel en pantalla con cada muerte de la BG: quién mató a quién y con qué.", "/muertes",
function()

AddelineKillDB = AddelineKillDB or {}
local DB = AddelineKillDB
local defaults = { onlyPvP = true, onlyEnemies = false, scope = "mapa", chat = false,
                   maxRows = 6, showTime = 10, locked = true, point = nil }
for k, v in pairs(defaults) do if DB[k] == nil then DB[k] = v end end

local CanRead = Addeline.CanRead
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

-- nombre, clase y si es mascota, a partir del GUID (nil si esta protegido)
local function InfoOfGUID(guid)
    if not guid or not CanRead(guid) then return end
    local ok, _, eng, _, _, _, name = pcall(GetPlayerInfoByGUID, guid)
    if ok and CanRead(name) and name and name ~= "" then return name, eng, false end
    local n = UnitNameFromGUID(guid)
    if CanRead(n) and n and n ~= "" then return n, nil, true end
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
anchorBg:SetAllPoints(); anchorBg:SetColorTexture(0.7, 0.4, 1, 0.35)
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

local function NewRow(fresh)
    local r = not fresh and table.remove(pool)
    if r then return r end
    r = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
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

-- datos protegidos: se pintan tal cual en columnas de ancho fijo
local secretPool = {}

local function Recycle(r)
    r:Hide()
    local p = r.secret and secretPool or pool
    p[#p + 1] = r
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
        Recycle(table.remove(rows))
    end
    Layout()

    if DB.chat then
        local verb = k.mine and "|cffffd100mataste a|r" or (k.enemyDied and "|cff33ff33mató a|r" or "|cffff4444mató a|r")
        DEFAULT_CHAT_FRAME:AddMessage(("|T%s:13|t %s %s %s"):format(SKULL, r.killer:GetText(), verb, r.victim:GetText()))
    end
    return r
end

local function AddSecretRow(src, e)
    local r = table.remove(secretPool)
    if not r then
        r = NewRow(true)
        r.secret = true
        r.killer:SetWidth(100); r.killer:SetJustifyH("RIGHT"); r.killer:SetWordWrap(false)
        r.victim:SetWidth(100); r.victim:SetJustifyH("LEFT"); r.victim:SetWordWrap(false)
        r:SetWidth(4 + 14 + 4 + 100 + 5 + 16 + 5 + 100 + 5 + 45)
    end
    r:SetBackdropBorderColor(1, 0.25, 0.25, 0.9)
    r.killer:SetText(e.sourceName or "?")
    local c = src.classFilename and RAID_CLASS_COLORS[src.classFilename]
    if c then r.victim:SetTextColor(c.r, c.g, c.b) else r.victim:SetTextColor(1, 1, 1) end
    r.victim:SetText(src.name)
    local ok, tex = pcall(C_Spell.GetSpellTexture, e.spellId)
    if not (ok and pcall(r.icon.SetTexture, r.icon, tex)) then r.icon:SetTexture(ICON_UNKNOWN) end
    local ok2, t = pcall(AbbreviateLargeNumbers, e.amount)
    if ok2 then r.extra:SetText(t) else r.extra:SetText("") end
    r.born = GetTime()
    r:SetAlpha(1)
    r:Show()
    table.insert(rows, 1, r)
    while #rows > DB.maxRows do Recycle(table.remove(rows)) end
    Layout()
end

local fader = CreateFrame("Frame")
fader:SetScript("OnUpdate", function()
    local now, changed = GetTime(), false
    for i = #rows, 1, -1 do
        local r = rows[i]
        local age = now - r.born
        if age > DB.showTime + 1 then
            table.remove(rows, i); Recycle(r); changed = true
        elseif age > DB.showTime then
            r:SetAlpha(1 - (age - DB.showTime))
        end
    end
    if changed then Layout() end
end)

------------------------------------------------------------------------
-- Muertes cercanas
------------------------------------------------------------------------
local ICON_KILL = "Interface\\Icons\\INV_Sword_04"
local waiting = {}      -- { guid, t }: muertes que esperan saber quien fue
local killers = {}      -- [guid victima] = { guid, t }  (kills de tu grupo)
local shownDead = {}    -- [guid] = momento en que ya se mostro
local seenRecap = {}    -- [id del resumen] = true
local facOf, classOf = {}, {}   -- por nombre, del marcador

local function Allowed(enemyDied)
    return (inPvP or not DB.onlyPvP) and (enemyDied or not DB.onlyEnemies)
end

local function InMyGroup(guid)
    if guid == playerGUID then return true end
    local pre = IsInRaid() and "raid" or "party"
    for i = 1, GetNumGroupMembers() do
        local g = UnitGUID(pre .. i)
        if CanRead(g) and g == guid then return true end
    end
    return false
end

local function Queue(guid)
    if not CanRead(guid) or not guid or not guid:find("^Player%-") then return end
    local now = GetTime()
    if shownDead[guid] and now - shownDead[guid] < 8 then return end
    for _, w in ipairs(waiting) do if w.guid == guid then return end end
    waiting[#waiting + 1] = { guid = guid, t = now, ally = InMyGroup(guid) }
end

local function OnPartyKill(attacker, target)
    if not (CanRead(attacker) and CanRead(target)) or not target then return end
    killers[target] = { guid = attacker, t = GetTime() }
    Queue(target)
end

local function ShowDeath(w)
    shownDead[w.guid] = GetTime()
    local name, class = InfoOfGUID(w.guid)
    if not name then return end
    local short = StripName(name)
    recentNear[short] = GetTime()
    local kill = killers[w.guid]
    killers[w.guid] = nil
    local mine = GetBattlefieldArenaFaction()
    local enemyDied = not w.ally and (kill ~= nil or facOf[short] == nil or facOf[short] ~= mine)
    if not Allowed(enemyDied) then return end
    local k = { victim = name, victimClass = class, enemyDied = enemyDied, icon = ICON_KILL }
    if kill then
        local kn, kc, pet = InfoOfGUID(kill.guid)
        k.mine = (kill.guid == playerGUID)
        if kn then
            k.killer, k.killerClass = pet and (StripName(kn) .. " (mascota)") or kn, kc
            recentKillers[StripName(kn)] = GetTime()
        end
    end
    local r = AddRow(k)
    if not k.killer and not k.mine and inPvP then pending[short] = { r = r, born = r.born, t = GetTime() } end
end

-- muertes de tu grupo: el medidor del juego trae el resumen de cada una
local function ScanRecaps(seedOnly)
    local ok, s = pcall(C_DamageMeter.GetCombatSessionFromType, Enum.DamageMeterSessionType.Overall, Enum.DamageMeterType.Deaths)
    for _, src in ipairs(ok and s and s.combatSources or {}) do
        local id = src.deathRecapID
        if id and id ~= 0 and not seenRecap[id] then
            local okE, evs = pcall(C_DeathRecap.GetRecapEvents, id)
            local e = okE and evs and evs[1]
            if seedOnly then
                seenRecap[id] = true
            elseif e then
                seenRecap[id] = true
                local readable = CanRead(src.name) and CanRead(src.sourceGUID) and CanRead(e.sourceName)
                    and CanRead(e.spellId) and CanRead(e.amount) and CanRead(e.event) and CanRead(e.environmentalType)
                -- esta muerte ya venia en camino por el aviso del juego: no repetirla
                for i, w in ipairs(waiting) do
                    if w.ally and (not readable or w.guid == src.sourceGUID) then
                        shownDead[w.guid] = GetTime()
                        table.remove(waiting, i)
                        break
                    end
                end
                if Allowed(false) then
                    if readable then
                        if src.sourceGUID then shownDead[src.sourceGUID] = GetTime() end
                        recentNear[StripName(src.name)] = GetTime()
                        local k = { victim = src.name, victimClass = src.classFilename, enemyDied = false, amount = e.amount }
                        if e.event == "ENVIRONMENTAL_DAMAGE" then
                            local env = ENV[strupper(tostring(e.environmentalType or ""))]
                            k.icon, k.note = env and env[2] or ICON_UNKNOWN, env and env[1] or "entorno"
                        else
                            k.icon = e.event == "SWING_DAMAGE" and ICON_MELEE
                                or e.spellId and C_Spell.GetSpellTexture(e.spellId) or ICON_UNKNOWN
                            if e.sourceName and e.sourceName ~= "" then
                                k.killer, k.killerClass = e.sourceName, classOf[StripName(e.sourceName)]
                            end
                        end
                        AddRow(k)
                    else
                        AddSecretRow(src, e)
                    end
                end
            end
        end
    end
end

local near = CreateFrame("Frame")
local nearAcc = 0
near:SetScript("OnUpdate", function(self, e)
    nearAcc = nearAcc + e
    if nearAcc < 0.2 then return end
    nearAcc = 0
    local now = GetTime()
    for i = #waiting, 1, -1 do
        local w = waiting[i]
        -- a las de tu grupo se les da tiempo de que llegue el resumen (trae el hechizo)
        if now - w.t > (w.ally and 2 or 0.4) then
            table.remove(waiting, i)
            ShowDeath(w)
        end
    end
    for g, k in pairs(killers) do if now - k.t > 10 then killers[g] = nil end end
end)

------------------------------------------------------------------------
-- Muertes de todo el mapa (marcador de la BG)
------------------------------------------------------------------------
local prevScore = {}
local seeded = false
local scoreTimer = 0

local function ScanScore()
    local myFaction = GetBattlefieldArenaFaction()
    local now = GetTime()
    local deaths, kbs = {}, {}
    for i = 1, GetNumBattlefieldScores() do
        local info = C_PvP.GetScoreInfo(i)
        local name = info and info.name
        if name then
            facOf[StripName(name)], classOf[StripName(name)] = info.faction, info.classToken
        end
        -- durante la partida los numeros vienen protegidos: solo sirven si se dejan leer
        if name and CanRead(info.killingBlows) and CanRead(info.deaths) then
            local kb, dead, faction, classToken = info.killingBlows, info.deaths, info.faction, info.classToken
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
ev:RegisterEvent("UNIT_DIED")
ev:RegisterEvent("PARTY_KILL")
ev:RegisterEvent("DAMAGE_METER_COMBAT_SESSION_UPDATED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("UPDATE_BATTLEFIELD_SCORE")
ev:SetScript("OnEvent", function(self, event, ...)
    if event == "UNIT_DIED" then
        if inPvP or not DB.onlyPvP then Queue((...)) end
    elseif event == "PARTY_KILL" then
        if inPvP or not DB.onlyPvP then OnPartyKill(...) end
    elseif event == "DAMAGE_METER_COMBAT_SESSION_UPDATED" then
        if (...) == Enum.DamageMeterType.Deaths then ScanRecaps() end
    elseif event == "UPDATE_BATTLEFIELD_SCORE" then
        if inPvP then ScanScore() end
    else
        playerGUID = UnitGUID("player")
        playerName = UnitName("player")
        local _, itype = IsInInstance()
        inPvP = (itype == "pvp" or itype == "arena")
        wipe(waiting); wipe(killers); wipe(shownDead); wipe(facOf); wipe(classOf); wipe(pending); wipe(recentNear); wipe(recentKillers); wipe(prevScore)
        seeded = false
        ScanRecaps(true)   -- las muertes viejas no se vuelven a mostrar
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
        DB.scope = "cerca"; Say("solo muertes cerca de ti (tu grupo y lo que ve el juego a tu alrededor)")
    elseif cmd == "mapa" then
        DB.scope = "mapa"; Say("muertes de todo el mapa, cuando el juego deja leer el marcador")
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
