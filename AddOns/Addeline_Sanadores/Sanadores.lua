Addeline.RegisterModule("Addeline_Sanadores", "sanadores", "Marca Sanadores", "Circulo verde sobre los sanadores enemigos (tecla V) y rombo azul sobre los aliados (Mayus+V).", "/sanadores", function()
--[[
  Addeline Marca Sanadores  -  by Camilo Andres Serrano Sanchez (Addeline)
  Cliente 4.3.4 (Interface 40300)

  Pone un icono de sanador encima de la placa de nombre (la barra sobre la
  cabeza) de los sanadores enemigos (circulo verde) y de los aliados (rombo
  azul). El aviso del chat dice si el sanador enemigo estuvo desde el inicio
  de la BG o si entro despues (y en que minuto).

  Como detecta a los sanadores:
    1. Registro de combate: un enemigo lanza un hechizo que SOLO usan los
       sanadores (Toque de penitencia, Choque sagrado, Mareas Vivas, ...).
    2. Marcador de la BG/arena: si el servidor envia la especializacion
       (Restauracion, Sagrado, Disciplina).

  En el 4.3.4 las placas de nombre no dicen de que unidad son, asi que se
  reconocen por el NOMBRE escrito en la placa. Necesitas tener activadas las
  placas de nombre enemigas (tecla V).
]]

local ADDON_NAME = "Addeline"
local band = bit.band

local defaults = {
    size     = 34,
    announce = true,
    allies   = true,   -- rombo azul sobre los sanadores de tu bando
    allySize = 26,
}

local DB
local healers = {}      -- [nombre] = motivo (enemigos)
local allyHealers = {}  -- [nombre] = motivo (aliados)
local pendingAnnounce = {}  -- avisos esperando la primera lectura del marcador
-- quien estaba en la BG y desde cuando (para decir si el sanador estuvo desde el inicio)
local seen = {}         -- [nombre] = segundos de partida en que se le vio por primera vez
local baseline = nil    -- segundos de partida de nuestra primera lectura del marcador
local maxScores = 0
local plates  = {}      -- [placa] = { name = FontString, icon = Frame }
local knownChildren = 0

-- Hechizos exclusivos de especializaciones sanadoras (4.3.4)
local HEALER_SPELLS = {
    -- Sacerdote Disciplina
    [47540] = "Disciplina", [47750] = "Disciplina", [62618] = "Disciplina", [33206] = "Disciplina",
    -- Sacerdote Sagrado
    [34861] = "Sagrado", [47788] = "Sagrado", [88684] = "Sagrado", [724] = "Sagrado",
    -- Paladin Sagrado
    [20473] = "Sagrado", [25914] = "Sagrado", [53563] = "Sagrado", [85222] = "Sagrado", [31842] = "Sagrado",
    -- Chaman Restauracion
    [61295] = "Restauración", [974] = "Restauración", [16190] = "Restauración", [98008] = "Restauración",
    -- Druida Restauracion
    [18562] = "Restauración", [48438] = "Restauración", [33891] = "Restauración",
}

local HEALER_SPECS = {
    ["Restauración"] = true, ["Restauracion"] = true, ["Restoration"] = true,
    ["Sagrado"] = true, ["Holy"] = true,
    ["Disciplina"] = true, ["Discipline"] = true,
}

local HOSTILE_PLAYER = COMBATLOG_OBJECT_REACTION_HOSTILE
local FRIENDLY       = COMBATLOG_OBJECT_REACTION_FRIENDLY
local TYPE_PLAYER    = COMBATLOG_OBJECT_TYPE_PLAYER

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffcc66ffAddeline Sanadores|r: " .. msg)
end

local function StripRealm(name)
    return name and (name:gsub("%-.*$", "")) or nil
end

-- Icono propio del addon (healer.tga, 64x64 con transparencia)
local ICON_TEX = "Interface\\AddOns\\Addeline\\media\\healer"
local ALLY_TEX = "Interface\\AddOns\\Addeline\\media\\healer_ally"   -- rombo azul

------------------------------------------------------------------------
-- Placas de nombre
------------------------------------------------------------------------
local function IsNamePlate(frame)
    local n = frame:GetName()
    if n and not n:find("^NamePlate") then return false end
    local regions = { frame:GetRegions() }
    for i = 1, #regions do
        local r = regions[i]
        if r and r:GetObjectType() == "Texture" then
            local tex = r:GetTexture()
            if type(tex) == "string" and tex:lower():find("nameplate%-border") then return true end
        end
    end
    return false
end

local function FindNameText(frame)
    local regions = { frame:GetRegions() }
    for i = 1, #regions do
        local r = regions[i]
        if r and r:GetObjectType() == "FontString" then
            local t = r:GetText()
            if t and t ~= "" and t ~= "??" and not tonumber(t) then return r end
        end
    end
end

local function CreateIcon(plate)
    local icon = CreateFrame("Frame", nil, plate)
    icon:SetFrameLevel(plate:GetFrameLevel() + 10)
    icon:SetSize(DB.size, DB.size)
    icon:SetPoint("BOTTOM", plate, "TOP", 0, -4)
    local tex = icon:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints()
    tex:SetTexture(ICON_TEX)
    icon.tex = tex
    icon:Hide()
    return icon
end

local function ShowIcon(icon, texPath, size)
    if icon.cur ~= texPath then icon.tex:SetTexture(texPath); icon.cur = texPath end
    if icon:GetWidth() ~= size then icon:SetSize(size, size) end
    icon:Show()
end

local function ScanChildren()
    local n = WorldFrame:GetNumChildren()
    if n == knownChildren then return end
    knownChildren = n
    local children = { WorldFrame:GetChildren() }
    for i = 1, #children do
        local c = children[i]
        if not plates[c] and IsNamePlate(c) then
            plates[c] = { icon = CreateIcon(c) }
        end
    end
end

local function UpdatePlates()
    for plate, info in pairs(plates) do
        if plate:IsShown() then
            if not info.name then info.name = FindNameText(plate) end
            local name = info.name and info.name:GetText()
            if name then name = name:gsub("%s*%(%*%)$", "") end  -- jugadores de otro reino: "Nombre (*)"
            if name and healers[name] then
                ShowIcon(info.icon, ICON_TEX, DB.size)
            elseif name and DB.allies and allyHealers[name] then
                ShowIcon(info.icon, ALLY_TEX, DB.allySize)
            else
                info.icon:Hide()
            end
        end
    end
end

------------------------------------------------------------------------
-- Deteccion de sanadores
------------------------------------------------------------------------
-- segundos que lleva la partida (nil si el cliente no lo da)
local function RunTime()
    local ms = GetBattlefieldInstanceRunTime and GetBattlefieldInstanceRunTime()
    if ms and ms > 0 then return ms / 1000 end
end

local inInstance, inArena = false, false
local START_WINDOW = 150   -- 2 min de preparacion + margen

-- "desde el inicio" / "entró en el min X" / "ya estaba cuando llegaste"
local function ArrivalText(name)
    if inArena then return "desde el inicio" end
    local first = seen[name]
    if first == nil then
        -- no sale en el marcador todavia: acaba de entrar
        return "|cffff9900acaba de entrar|r"
    end
    if first <= START_WINDOW then return "desde el inicio" end
    if baseline and first > baseline + 1 then
        local rt = RunTime()
        if rt and rt - first < 60 then return "|cffff9900acaba de entrar|r" end
        return ("|cffffd100entró en el min %d|r"):format(math.floor(first / 60))
    end
    return "|cff999999ya estaba cuando llegaste|r"
end

local function Announce(name, reason)
    Print(("sanador enemigo: |cff33ff33%s|r (%s) - %s"):format(name, reason, ArrivalText(name)))
end

local function AddHealer(name, reason)
    name = StripRealm(name)
    if not name or healers[name] then return end
    allyHealers[name] = nil
    healers[name] = reason
    if DB.announce then
        if inInstance and not inArena and not baseline then
            pendingAnnounce[name] = reason      -- se avisa al leer el marcador
            RequestBattlefieldScoreData()
        else
            Announce(name, reason)
        end
    end
end

local function AddAllyHealer(name, reason)
    name = StripRealm(name)
    if not name or allyHealers[name] or healers[name] or name == UnitName("player") then return end
    allyHealers[name] = reason
end

local function OnCombatLog(...)
    local _, ev, _, _, srcName, srcFlags, _, _, _, _, _, spellId = ...
    if not srcName or not spellId then return end
    if ev ~= "SPELL_CAST_SUCCESS" and ev ~= "SPELL_HEAL" and ev ~= "SPELL_AURA_APPLIED" then return end
    local spec = HEALER_SPELLS[spellId]
    if not spec then return end
    local flags = srcFlags or 0
    if band(flags, TYPE_PLAYER) == 0 then return end
    if band(flags, HOSTILE_PLAYER) ~= 0 then
        AddHealer(srcName, spec)
    elseif band(flags, FRIENDLY) ~= 0 then
        AddAllyHealer(srcName, spec)
    end
end

local function ReadScoreboard()
    if not GetNumBattlefieldScores then return end
    local myFaction = GetBattlefieldArenaFaction and GetBattlefieldArenaFaction()
    local n = GetNumBattlefieldScores()
    -- si el marcador esta filtrado por faccion (menos gente de la normal) no sirve
    -- para saber quien entro
    local full = n >= maxScores * 0.7
    if n > maxScores then maxScores = n end
    local rt = RunTime() or 0
    for i = 1, n do
        local t = { GetBattlefieldScore(i) }
        local name, faction = StripRealm(t[1]), t[6]
        if name then
            if full and seen[name] == nil then seen[name] = rt end
            local spec
            for j = #t, 7, -1 do   -- la especializacion suele venir al final
                local v = t[j]
                if type(v) == "string" and HEALER_SPECS[v] then spec = v; break end
            end
            if spec then
                if myFaction == nil or faction ~= myFaction then AddHealer(name, spec)
                else AddAllyHealer(name, spec) end
            end
        end
    end
    if full and n > 0 and not baseline then
        baseline = rt
        for name, reason in pairs(pendingAnnounce) do Announce(name, reason) end
        wipe(pendingAnnounce)
    end
end

------------------------------------------------------------------------
-- Bucle principal
------------------------------------------------------------------------
local scoreTimer, acc = 0, 0
local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function(self, e)
    if not DB then return end
    acc = acc + e
    if acc < 0.15 then return end
    scoreTimer = scoreTimer + acc
    acc = 0
    ScanChildren()
    UpdatePlates()
    if inInstance and scoreTimer > (baseline and 10 or 3) then
        scoreTimer = 0
        RequestBattlefieldScoreData()
    end
end)

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("UPDATE_BATTLEFIELD_SCORE")
ev:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
ev:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON_NAME then return end
        AddelineSanadoresDB = AddelineSanadoresDB or {}
        DB = AddelineSanadoresDB
        for k, v in pairs(defaults) do if DB[k] == nil then DB[k] = v end end
        return
    end
    if not DB then return end
    if event == "PLAYER_ENTERING_WORLD" then
        local _, itype = IsInInstance()
        local was = inInstance
        inInstance = (itype == "pvp" or itype == "arena")
        inArena = (itype == "arena")
        if not (was and inInstance) then   -- nueva BG (o salimos): empezar de cero
            wipe(healers); wipe(allyHealers); wipe(seen); wipe(pendingAnnounce)
            baseline, maxScores = nil, 0
        end
        scoreTimer = 15
    elseif event == "UPDATE_BATTLEFIELD_SCORE" then
        if inInstance then ReadScoreboard() end
    elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
        OnCombatLog(...)
    end
end)

------------------------------------------------------------------------
-- Comandos: /sanadores
------------------------------------------------------------------------
local function OnOff(v) return v and "|cff33ff33on|r" or "|cffff3333off|r" end

SLASH_ADDELINESANADORES1 = "/sanadores"
SLASH_ADDELINESANADORES2 = "/healers"
SlashCmdList.ADDELINESANADORES = function(msg)
    local cmd, arg = strsplit(" ", strlower(msg or ""))
    if cmd == "lista" then
        local n = 0
        for name, reason in pairs(healers) do
            n = n + 1; Print(("  |cffff5555enemigo|r %s (%s) - %s"):format(name, reason, ArrivalText(name)))
        end
        for name, reason in pairs(allyHealers) do
            n = n + 1; Print(("  |cff3399ffaliado|r %s (%s)"):format(name, reason))
        end
        if n == 0 then Print("no se han detectado sanadores todavía") end
    elseif cmd == "aliados" then
        DB.allies = not DB.allies
        Print("rombo azul sobre los sanadores aliados " .. OnOff(DB.allies) ..
              " (necesitas ver las placas aliadas: Mayús+V)")
    elseif cmd == "testaliado" then
        local name = UnitName("target")
        if name then allyHealers[name] = "prueba"; healers[name] = nil; Print("aliado de prueba: " .. name)
        else Print("selecciona a alguien primero") end
    elseif cmd == "test" then
        local name = UnitName("target")
        if name then
            healers[name] = "prueba"
            Print("marcado de prueba: " .. name .. " (necesitas ver su placa de nombre, tecla V / Mayús+V)")
        else
            Print("selecciona a alguien primero")
        end
    elseif cmd == "tamano" or cmd == "tamaño" then
        local n = tonumber(arg)
        if n and n >= 12 and n <= 80 then DB.size = n end
        Print("tamaño del icono: " .. DB.size)
    elseif cmd == "anunciar" then
        DB.announce = not DB.announce
        Print("avisar en el chat cuando se detecta un sanador " .. OnOff(DB.announce))
    elseif cmd == "limpiar" then
        wipe(healers); wipe(allyHealers); Print("lista de sanadores borrada")
    else
        Print("comandos:")
        Print("  /sanadores lista - ver sanadores detectados (enemigos y aliados)")
        Print("  /sanadores aliados - rombo azul sobre sanadores aliados (" .. (DB.allies and "on" or "off") .. ")")
        Print("  /sanadores testaliado - marcar tu objetivo como sanador aliado (para probar)")
        Print("  /sanadores test - marcar tu objetivo como sanador (para probar)")
        Print("  /sanadores tamano <12-80> - tamaño del icono (actual " .. DB.size .. ")")
        Print("  /sanadores anunciar - avisos en el chat (" .. (DB.announce and "on" or "off") .. ")")
        Print("  /sanadores limpiar - borrar la lista")
    end
end

-- el addon ya cargo: inicializar ahora la configuracion del modulo
ev:GetScript("OnEvent")(ev, "ADDON_LOADED", ADDON_NAME)
end)
