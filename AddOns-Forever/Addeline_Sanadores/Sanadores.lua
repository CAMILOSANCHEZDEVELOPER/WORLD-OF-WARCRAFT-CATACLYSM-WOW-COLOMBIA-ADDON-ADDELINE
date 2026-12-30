Addeline.RegisterModule("Addeline_Sanadores", "sanadores", "Marca Sanadores", "Circulo verde sobre los sanadores enemigos (tecla V) y rombo azul sobre los aliados (Mayus+V).", "/sanadores", function()
--[[
  Addeline Marca Sanadores  -  by Camilo Andres Serrano Sanchez (Addeline)
  World of Warcraft: Forever (Interface 16001)

  Pone un icono de sanador encima de la placa de nombre (la barra sobre la
  cabeza) de los sanadores enemigos (circulo verde) y de los aliados (rombo
  azul). El aviso del chat dice si el sanador enemigo estuvo desde el inicio
  de la BG o si entro despues (y en que minuto).

  Como detecta a los sanadores:
    1. Aliados: el rol que tienen asignado en el grupo o banda.
    2. Marcador de la BG: la especializacion. Durante la partida el juego la
       protege: el addon no puede leerla (ni marcar solo a esos enemigos), pero
       si mostrarla. Por eso el panel lista a los enemigos cuya CLASE puede
       curar, con su especializacion y la sanacion que llevan: asi se ve de un
       vistazo quien cura de verdad.
    3. Si el juego deja leer el dato, el sanador queda confirmado y sale con el
       icono sobre su placa de nombre (tecla V).
]]

local ADDON_NAME = "Addeline"
local CanRead = Addeline.CanRead

local defaults = {
    size     = 34,
    announce = true,
    allies   = true,   -- rombo azul sobre los sanadores de tu bando
    allySize = 26,
    possible = false,  -- icono transparente sobre enemigos cuya clase puede curar
    panel    = true,   -- lista pequena junto al minimapa durante la BG
    panelPoint = nil,
}

local DB
local healers = {}      -- [nombre] = motivo (enemigos)
local allyHealers = {}  -- [nombre] = motivo (aliados)
local pendingAnnounce = {}  -- avisos esperando la primera lectura del marcador
-- quien estaba en la BG y desde cuando (para decir si el sanador estuvo desde el inicio)
local seen = {}         -- [nombre] = segundos de partida en que se le vio por primera vez
local baseline = nil    -- segundos de partida de nuestra primera lectura del marcador
local maxScores = 0
local gone = {}         -- [nombre] = true si estaba en el marcador y ya no (salio de la BG)
local classOf = {}      -- [nombre] = clase (WARRIOR, PRIEST, ...)
local plates  = {}      -- [unidad de la placa] = icono
local cands   = {}      -- [nombre] = { spec, heal }: enemigos cuya clase puede curar
local HEAL_CLASS = { PRIEST = true, PALADIN = true, SHAMAN = true, DRUID = true, MONK = true, EVOKER = true }

local HEALER_SPECS = {
    ["Restauración"] = true, ["Restauracion"] = true, ["Restoration"] = true,
    ["Sagrado"] = true, ["Holy"] = true,
    ["Disciplina"] = true, ["Discipline"] = true,
}

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffcc66ffAddeline Sanadores|r: " .. msg)
end

local function StripRealm(name)
    return name and CanRead(name) and (name:gsub("%-.*$", "")) or nil
end

-- Icono propio del addon (healer.tga, 64x64 con transparencia)
local ICON_TEX = "Interface\\AddOns\\Addeline\\media\\healer"
local ALLY_TEX = "Interface\\AddOns\\Addeline\\media\\healer_ally"   -- rombo azul

------------------------------------------------------------------------
-- Placas de nombre
------------------------------------------------------------------------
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

local icons = {}   -- [placa] = icono (las placas se reutilizan)

local function UpdatePlate(unit)
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if not plate then return end
    local icon = icons[plate]
    if not icon then icon = CreateIcon(plate); icons[plate] = icon end
    local name = UnitIsPlayer(unit) and StripRealm((UnitName(unit)))
    icon:SetAlpha(1)
    if name and healers[name] then
        ShowIcon(icon, ICON_TEX, DB.size)
    elseif name and DB.allies and allyHealers[name] then
        ShowIcon(icon, ALLY_TEX, DB.allySize)
    elseif name and DB.possible and cands[name] then
        ShowIcon(icon, ICON_TEX, DB.size)
        icon:SetAlpha(0.45)
    else
        icon:Hide()
    end
    plates[unit] = icon
end

local function UpdatePlates()
    for unit in pairs(plates) do UpdatePlate(unit) end
end

------------------------------------------------------------------------
-- Deteccion de sanadores
------------------------------------------------------------------------
-- segundos que lleva la partida (nil si el cliente no lo da)
local function RunTime()
    local ms = GetBattlefieldInstanceRunTime and GetBattlefieldInstanceRunTime()
    if CanRead(ms) and ms and ms > 0 then return ms / 1000 end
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

-- aliados: rol asignado en el grupo
local function ScanRoles()
    local pre = IsInRaid() and "raid" or "party"
    for i = 1, GetNumGroupMembers() do
        local unit = pre .. i
        if UnitExists(unit) then
            local role, name = UnitGroupRolesAssigned(unit), StripRealm((UnitName(unit)))
            if name and CanRead(role) and role == "HEALER" then
                classOf[name] = select(2, UnitClass(unit))
                AddAllyHealer(name, "rol sanador")
            end
        end
    end
end

local healOf = {}   -- [nombre] = sanacion (puede venir protegida)

local function ReadScoreboard()
    local myFaction = GetBattlefieldArenaFaction()
    local n = GetNumBattlefieldScores()
    -- si el marcador esta filtrado por faccion (menos gente de la normal) no sirve
    -- para saber quien entro
    local full = n >= maxScores * 0.7
    if n > maxScores then maxScores = n end
    local rt = RunTime() or 0
    local present = {}
    for i = 1, n do
        local t = C_PvP.GetScoreInfo(i)
        local name, faction = StripRealm(t and t.name), t and t.faction
        if name then
            present[name] = true
            gone[name] = nil   -- si volvio, ya no esta "ido"
            if full and seen[name] == nil then seen[name] = rt end
            if t.classToken and RAID_CLASS_COLORS[t.classToken] then classOf[name] = t.classToken end
            local spec
            local known = CanRead(t.talentSpec)
            if known and t.talentSpec and HEALER_SPECS[t.talentSpec] then spec = t.talentSpec end
            local enemy = myFaction == nil or faction ~= myFaction
            -- protegido o sin especializacion: candidato por su clase
            if enemy and not spec and HEAL_CLASS[t.classToken or ""] and not (known and t.talentSpec and t.talentSpec ~= "") then
                cands[name] = { spec = t.talentSpec, heal = t.healingDone }
            else
                cands[name] = nil
            end
            if enemy and spec then healOf[name] = t.healingDone end
            if spec then
                if myFaction == nil or faction ~= myFaction then AddHealer(name, spec)
                else AddAllyHealer(name, spec) end
            end
        end
    end
    -- sanadores que estaban en el marcador y ya no aparecen: salieron de la BG
    if full and n > 0 then
        for _, list in ipairs({ healers, allyHealers, cands }) do
            for name in pairs(list) do
                if seen[name] ~= nil and not present[name] then gone[name] = true end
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
-- Lista pequena junto al minimapa: sanadores enemigos y aliados (nombre y clase)
------------------------------------------------------------------------
local CLASS_ES = {
    WARRIOR = "Guerrero", PALADIN = "Paladín", HUNTER = "Cazador", ROGUE = "Pícaro",
    PRIEST = "Sacerdote", DEATHKNIGHT = "DK", MONK = "Monje", EVOKER = "Evocador", SHAMAN = "Chamán", MAGE = "Mago",
    WARLOCK = "Brujo", DRUID = "Druida",
}
local MAX_ROWS = 6   -- por bando

local panel = CreateFrame("Frame", "AddelineSanadoresPanel", UIParent, "BackdropTemplate")
panel:SetWidth(230)
panel:SetFrameStrata("HIGH")   -- por encima de las barras de accion
panel:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 },
})
panel:SetBackdropColor(0.04, 0.02, 0.08, 0.75)
panel:SetBackdropBorderColor(0.7, 0.4, 1, 0.8)
panel:SetMovable(true)
panel:SetClampedToScreen(true)
panel:RegisterForDrag("LeftButton")
panel:EnableMouse(true)
panel:SetScript("OnDragStart", function(self) self:StartMoving() end)
panel:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    DB.panelPoint = { p, rp, x, y }
end)
panel:Hide()

local panelTest = false   -- mostrarla fuera de BG (vista previa al abrirla con /sanadores)

-- boton X para cerrarla (se vuelve a abrir con /sanadores)
local closeBtn = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
closeBtn:SetSize(18, 18)
closeBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 2, 2)
closeBtn:SetFrameLevel(panel:GetFrameLevel() + 5)
closeBtn:SetScript("OnClick", function()
    DB.panel = false
    panelTest = false
    panel:Hide()
    Print("lista de sanadores cerrada. Escribe |cffffd100/sanadores|r para abrirla otra vez.")
end)

local rows = {}
local function Row(i)
    if not rows[i] then
        local fs = panel:CreateFontString(nil, "OVERLAY")
        fs:SetFont("Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
        fs:SetJustifyH("LEFT")
        fs:SetWidth(112)
        fs:SetHeight(12)
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        fs:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -4 - (i - 1) * 12)
        -- columnas aparte: el juego deja pintar un dato protegido, no unirlo a otro texto
        local function col(x, w, justify)
            local c = panel:CreateFontString(nil, "OVERLAY")
            c:SetFont("Fonts\\FRIZQT__.TTF", 9, "OUTLINE")
            c:SetWidth(w); c:SetHeight(12)
            c:SetJustifyH(justify)
            c:SetWordWrap(false)
            c:SetTextColor(0.75, 0.75, 0.75)
            c:SetPoint("TOPLEFT", panel, "TOPLEFT", x, -4 - (i - 1) * 12)
            return c
        end
        fs.spec = col(118, 62, "LEFT")
        fs.heal = col(182, 42, "RIGHT")
        fs.heal:SetTextColor(0.4, 1, 0.5)
        rows[i] = fs
    end
    return rows[i]
end

local function ClassHex(class)
    local c = class and RAID_CLASS_COLORS[class]
    if not c then return "ffcccccc" end
    return ("ff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255)
end

local function PlacePanel()
    panel:ClearAllPoints()
    if DB.panelPoint then
        panel:SetPoint(DB.panelPoint[1], UIParent, DB.panelPoint[2], DB.panelPoint[3], DB.panelPoint[4])
    else
        -- a la izquierda de las barras de accion verticales, bajo el minimapa
        -- (en proporcion a la pantalla para que sirva en cualquier resolucion)
        local w, h = UIParent:GetWidth(), UIParent:GetHeight()
        panel:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -math.floor(w * 0.0657 + 0.5), -math.floor(h * 0.2618 + 0.5))
    end
end

-- los que siguen en la BG primero (alfabetico); los que se fueron al final
local function SortedNames(t)
    local list = {}
    for name in pairs(t) do list[#list + 1] = name end
    table.sort(list, function(a, b)
        local ga, gb = gone[a] and 1 or 0, gone[b] and 1 or 0
        if ga ~= gb then return ga < gb end
        return a < b
    end)
    return list
end

local function UpdatePanel()
    if not DB.panel or not (inInstance or panelTest) then panel:Hide(); return end
    local enemies = SortedNames(healers)
    local allies = DB.allies and SortedNames(allyHealers) or {}
    local i = 0
    local function add(text, spec, heal)
        i = i + 1
        local r = Row(i)
        r:SetText(text); r:Show()
        r.spec:SetText(spec or ""); r.spec:Show()
        local ok, t = pcall(AbbreviateLargeNumbers, heal or 0)
        if heal and ok then r.heal:SetText(t) else r.heal:SetText("") end
        r.heal:Show()
    end
    local function side(title, list)
        add(title)
        if #list == 0 then add("  |cff777777(ninguno visto)|r") end
        for k = 1, math.min(MAX_ROWS, #list) do
            local name = list[k]
            local class = classOf[name]
            if gone[name] then
                add(("  |cff555555%s %s (se fue)|r"):format(name, class and CLASS_ES[class] or ""))
            else
                add(("  |c%s%s|r"):format(ClassHex(class), name), class and CLASS_ES[class], healOf[name])
            end
        end
        if #list > MAX_ROWS then add(("  |cff999999+%d más|r"):format(#list - MAX_ROWS)) end
    end
    side("|cffff7777Sanadores enemigos|r", enemies)
    -- los que pueden curar por su clase: el dato protegido lo pinta el juego
    local maybe = SortedNames(cands)
    if #maybe > 0 then
        add("|cffffb366Pueden curar|r", "|cff888888espec.|r")
        rows[i].heal:SetText("|cff888888cura|r")
        for k = 1, math.min(8, #maybe) do
            local name = maybe[k]
            if gone[name] then add(("  |cff555555%s (se fue)|r"):format(name))
            else
                local c = cands[name]
                add(("  |c%s%s|r"):format(ClassHex(classOf[name]), name), c.spec, c.heal)
            end
        end
        if #maybe > 8 then add(("  |cff999999+%d más|r"):format(#maybe - 8)) end
    end
    if DB.allies then side("|cff66b3ffSanadores aliados|r", allies) end
    for k = i + 1, #rows do rows[k]:Hide(); rows[k].spec:Hide(); rows[k].heal:Hide() end
    panel:SetHeight(i * 12 + 8)
    panel:Show()
end

------------------------------------------------------------------------
-- Bucle principal
------------------------------------------------------------------------
local scoreTimer, acc, panelTimer = 0, 0, 0
local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function(self, e)
    if not DB then return end
    acc = acc + e
    if acc < 0.15 then return end
    scoreTimer = scoreTimer + acc
    acc = 0
    UpdatePlates()
    panelTimer = panelTimer + 0.15
    if panelTimer > 0.5 then panelTimer = 0; UpdatePanel() end
    if inInstance and scoreTimer > (baseline and 10 or 3) then
        scoreTimer = 0
        RequestBattlefieldScoreData()
    end
end)

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("UPDATE_BATTLEFIELD_SCORE")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("PLAYER_ROLES_ASSIGNED")
ev:RegisterEvent("NAME_PLATE_UNIT_ADDED")
ev:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
ev:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON_NAME then return end
        AddelineSanadoresDB = AddelineSanadoresDB or {}
        DB = AddelineSanadoresDB
        for k, v in pairs(defaults) do if DB[k] == nil then DB[k] = v end end
        PlacePanel()
        return
    end
    if not DB then return end
    if event == "PLAYER_ENTERING_WORLD" then
        local _, itype = IsInInstance()
        local was = inInstance
        inInstance = (itype == "pvp" or itype == "arena")
        inArena = (itype == "arena")
        if not (was and inInstance) then   -- nueva BG (o salimos): empezar de cero
            wipe(healers); wipe(allyHealers); wipe(seen); wipe(pendingAnnounce); wipe(classOf); wipe(gone); wipe(cands); wipe(healOf)
            baseline, maxScores = nil, 0
        end
        if inInstance then panelTest = false; ScanRoles() end
        scoreTimer = 15
    elseif event == "UPDATE_BATTLEFIELD_SCORE" then
        if inInstance then ReadScoreboard() end
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        UpdatePlate((...))
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        local icon = plates[(...)]
        if icon then icon:Hide() end
        plates[(...)] = nil
    elseif inInstance then
        ScanRoles()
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
    if cmd == "" or cmd == nil or cmd == "mover" then
        DB.panel = true
        if not inInstance then panelTest = true end
        UpdatePanel()
        Print("lista de sanadores abierta: arrástrala con clic sostenido, ciérrala con la X. (|cffffd100/sanadores ayuda|r para ver los comandos)")
    elseif cmd == "lista" then
        local n = 0
        for name, reason in pairs(healers) do
            n = n + 1; Print(("  |cffff5555enemigo|r %s (%s) - %s%s"):format(name, reason, ArrivalText(name), gone[name] and " |cff777777(se fue)|r" or ""))
        end
        for name, reason in pairs(allyHealers) do
            n = n + 1; Print(("  |cff3399ffaliado|r %s (%s)%s"):format(name, reason, gone[name] and " |cff777777(se fue)|r" or ""))
        end
        if n == 0 then Print("no se han detectado sanadores todavía") end
    elseif cmd == "panel" then
        DB.panel = not DB.panel; UpdatePanel()
        Print("lista de sanadores junto al minimapa " .. OnOff(DB.panel))
    elseif cmd == "reset" then
        DB.panelPoint = nil; PlacePanel(); Print("lista de sanadores en su lugar")
    elseif cmd == "aliados" then
        DB.allies = not DB.allies
        Print("rombo azul sobre los sanadores aliados " .. OnOff(DB.allies) ..
              " (necesitas ver las placas aliadas: Mayús+V)")
    elseif cmd == "posibles" then
        DB.possible = not DB.possible
        Print("icono transparente sobre enemigos cuya clase puede curar " .. OnOff(DB.possible))
    elseif cmd == "testaliado" then
        local name = StripRealm((UnitName("target")))
        if name then allyHealers[name] = "prueba"; healers[name] = nil; classOf[name] = select(2, UnitClass("target")); Print("aliado de prueba: " .. name)
        else Print("selecciona a alguien primero") end
    elseif cmd == "test" then
        local name = StripRealm((UnitName("target")))
        if name then
            healers[name] = "prueba"; classOf[name] = select(2, UnitClass("target"))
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
        wipe(healers); wipe(allyHealers); wipe(gone); wipe(cands); Print("lista de sanadores borrada")
    else
        Print("comandos:")
        Print("  /sanadores - abrir la lista junto al minimapa (se mueve con clic sostenido, X para cerrarla)")
        Print("  /sanadores reset - volver la lista a su lugar")
        Print("  /sanadores lista - ver sanadores detectados en el chat (enemigos y aliados)")
        Print("  /sanadores aliados - rombo azul sobre sanadores aliados (" .. (DB.allies and "on" or "off") .. ")")
        Print("  /sanadores posibles - icono transparente sobre enemigos cuya clase puede curar (" .. (DB.possible and "on" or "off") .. ")")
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
