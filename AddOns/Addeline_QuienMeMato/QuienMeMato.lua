Addeline.RegisterModule("Addeline_QuienMeMato", "qmm", "Quien me mato", "Al morir te dice quien te mato, con que hechizo y cuanto dano.", "/qmm", function()
--[[
  Addeline ¿Quién me mató?  -  by Camilo Andres Serrano Sanchez (Addeline)
  Cliente 4.3.4 (Interface 40300)

  Al morir muestra quien te dio el golpe final, con que hechizo, cuanto dano
  y si fue critico. Lo dice en el chat y en un letrero en pantalla.
]]

local ADDON_NAME = "Addeline"
local band = bit.band

local defaults = {
    chat    = true,
    screen  = true,
    onlyPvP = false,
    locked  = true,
    point   = nil,
    minimized = false,
}

local DB
local playerGUID
local hits = {}          -- ultimos golpes recibidos
local reportAt           -- momento en que se reporta la muerte

local ENV = {
    FALLING = "una caída", DROWNING = "ahogamiento", FATIGUE = "fatiga",
    FIRE = "fuego", LAVA = "lava", SLIME = "ácido",
}

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffcc66ffAddeline ¿Quién me mató?|r " .. msg)
end

-- 45231 -> "45.231"
local function Fmt(n)
    local s = tostring(math.floor((n or 0) + 0.5))
    local out = s:reverse():gsub("(%d%d%d)", "%1."):reverse()
    if out:sub(1, 1) == "." then out = out:sub(2) end
    return out
end

------------------------------------------------------------------------
-- Letrero en pantalla
------------------------------------------------------------------------
local f = CreateFrame("Frame", "AddelineQMMFrame", UIParent)
f:SetSize(560, 70)
f:SetFrameStrata("HIGH")
f:SetMovable(true)
f:SetClampedToScreen(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", function(self) if not DB.locked then self:StartMoving() end end)
f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    DB.point = { p, rp, x, y }
end)
f:Hide()

-- estilo minimalista (igual al letrero de BG): fondo oscuro y borde fino morado
f:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 },
})
f:SetBackdropColor(0.04, 0.02, 0.08, 0.85)
f:SetBackdropBorderColor(0.7, 0.4, 1, 0.9)

local line1 = f:CreateFontString(nil, "OVERLAY")
line1:SetFont("Fonts\\FRIZQT__.TTF", 14, "OUTLINE")
line1:SetPoint("TOP", 0, -6)

local line2 = f:CreateFontString(nil, "OVERLAY")
line2:SetFont("Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
line2:SetPoint("TOP", line1, "BOTTOM", 0, -4)

local SHOW_TIME, FADE_TIME = 8, 1.5
local shownAt

-- boton para minimizar / ampliar el letrero
local minBtn = CreateFrame("Button", nil, f)
minBtn:SetSize(14, 14)
minBtn:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
minBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(DB.minimized and "Ampliar" or "Minimizar", 1, 1, 1)
    GameTooltip:Show()
end)
minBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

local function Resize()
    local w = line1:GetStringWidth()
    if not DB.minimized then w = math.max(w, line2:GetStringWidth()) end
    f:SetWidth(math.max(DB.minimized and 140 or 200, w + 48))
end

local function ApplyMin()
    line1:ClearAllPoints(); minBtn:ClearAllPoints()
    if DB.minimized then
        f:SetHeight(22)
        line1:SetFont("Fonts\\FRIZQT__.TTF", 12, "OUTLINE")
        line1:SetPoint("LEFT", 8, 0)
        line2:Hide()
        minBtn:SetPoint("RIGHT", -5, 0)
        minBtn:SetNormalTexture("Interface\\Buttons\\UI-PlusButton-Up")
        minBtn:SetPushedTexture("Interface\\Buttons\\UI-PlusButton-Down")
    else
        f:SetHeight(42)
        line1:SetFont("Fonts\\FRIZQT__.TTF", 14, "OUTLINE")
        line1:SetPoint("TOP", 0, -6)
        line2:Show()
        minBtn:SetPoint("TOPRIGHT", -5, -5)
        minBtn:SetNormalTexture("Interface\\Buttons\\UI-MinusButton-Up")
        minBtn:SetPushedTexture("Interface\\Buttons\\UI-MinusButton-Down")
    end
    Resize()
end
minBtn:SetScript("OnClick", function() DB.minimized = not DB.minimized; ApplyMin() end)

local function SetDefaultPoint()
    f:ClearAllPoints()
    f:SetPoint("TOP", UIParent, "TOP", 0, -math.floor(UIParent:GetHeight() * 0.30 + 0.5))
end

local function ApplySettings()
    f:EnableMouse(not DB.locked)
    if DB.point then
        f:ClearAllPoints()
        f:SetPoint(DB.point[1], UIParent, DB.point[2], DB.point[3], DB.point[4])
    else
        SetDefaultPoint()
    end
    ApplyMin()
end

local function ShowBanner(t1, t2)
    line1:SetText(t1)
    line2:SetText(t2 or "")
    Resize()
    f:SetAlpha(1)
    f:Show()
    shownAt = GetTime()
end

------------------------------------------------------------------------
-- Registro de combate
------------------------------------------------------------------------
local function OnCombatLog(...)
    local _, ev, _, srcGUID, srcName, srcFlags, _, dstGUID = ...
    if dstGUID ~= playerGUID then return end
    local h
    if ev == "SWING_DAMAGE" then
        local amount, overkill, _, _, _, _, critical = select(12, ...)
        h = { spell = "ataque cuerpo a cuerpo", amount = amount, overkill = overkill, crit = critical }
    elseif ev == "SPELL_DAMAGE" or ev == "SPELL_PERIODIC_DAMAGE" or ev == "RANGE_DAMAGE"
        or ev == "DAMAGE_SHIELD" or ev == "DAMAGE_SPLIT" then
        local _, spellName, _, amount, overkill, _, _, _, _, critical = select(12, ...)
        h = { spell = spellName, amount = amount, overkill = overkill, crit = critical,
              periodic = (ev == "SPELL_PERIODIC_DAMAGE") }
    elseif ev == "ENVIRONMENTAL_DAMAGE" then
        local envType, amount, overkill = select(12, ...)
        h = { env = ENV[envType] or tostring(envType), amount = amount, overkill = overkill }
    else
        return
    end
    h.t, h.src, h.srcGUID, h.srcFlags = GetTime(), srcName, srcGUID, srcFlags or 0
    hits[#hits + 1] = h
    if #hits > 15 then table.remove(hits, 1) end
end

local function FindKiller()
    local now = GetTime()
    for i = #hits, 1, -1 do
        local h = hits[i]
        if now - h.t > 5 then break end
        if h.overkill and h.overkill > 0 then return h end
    end
    local last = hits[#hits]
    if last and now - last.t <= 5 then return last end
end

local function KillerName(h)
    if h.srcGUID == playerGUID then return "|cffffffffti mismo|r", "" end
    local name = h.src or "Desconocido"
    name = (name:gsub("%-.*$", ""))
    local color, extra = "ffffffff", ""
    if band(h.srcFlags, COMBATLOG_OBJECT_TYPE_PLAYER) > 0 then
        local ok, locClass, engClass = pcall(GetPlayerInfoByGUID, h.srcGUID)
        if ok and engClass and RAID_CLASS_COLORS[engClass] then
            local c = RAID_CLASS_COLORS[engClass]
            color = ("ff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255)
        end
        if ok and locClass then extra = " (" .. locClass .. ")" end
    elseif band(h.srcFlags, COMBATLOG_OBJECT_TYPE_PET + COMBATLOG_OBJECT_TYPE_GUARDIAN) > 0 then
        color, extra = "ffff9933", " (mascota / invocación)"
    else
        color = "ffff5555"
    end
    return "|c" .. color .. name .. "|r", extra
end

local function Report()
    local h = FindKiller()
    wipe(hits)
    if DB.onlyPvP then
        local _, itype = IsInInstance()
        if itype ~= "pvp" and itype ~= "arena" then return end
    end

    local t1, t2
    if not h then
        t1 = "Moriste"
        t2 = "No se pudo saber qué te mató"
    elseif h.env then
        t1 = "Te mató |cffff8800" .. h.env .. "|r"
        t2 = Fmt(h.amount) .. " de daño"
    else
        local name, extra = KillerName(h)
        t1 = "Te mató " .. name .. extra
        local parts = { "con |cffffd100" .. (h.spell or "?") .. "|r" }
        parts[#parts + 1] = Fmt(h.amount) .. " de daño"
        if h.periodic then parts[#parts + 1] = "daño periódico" end
        if h.crit then parts[#parts + 1] = "|cffff3333¡CRÍTICO!|r" end
        t2 = table.concat(parts, "  ·  ")
    end

    if DB.chat then Print(t1 .. "  " .. t2) end
    if DB.screen then ShowBanner(t1, t2) end
end

f:SetScript("OnUpdate", function(self)
    if not shownAt then return end
    -- mientras tengas el mouse encima, el letrero no se desvanece
    if MouseIsOver(self) and GetTime() - shownAt > SHOW_TIME - 1 then
        shownAt = GetTime() - SHOW_TIME + 1
        self:SetAlpha(1)
    end
    local age = GetTime() - shownAt
    if age > SHOW_TIME + FADE_TIME then
        shownAt = nil; self:Hide()
    elseif age > SHOW_TIME then
        self:SetAlpha(1 - (age - SHOW_TIME) / FADE_TIME)
    end
end)

------------------------------------------------------------------------
-- Eventos
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_DEAD")
ev:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
ev:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON_NAME then return end
        AddelineQMMDB = AddelineQMMDB or {}
        DB = AddelineQMMDB
        for k, v in pairs(defaults) do if DB[k] == nil then DB[k] = v end end
        ApplySettings()
    elseif event == "PLAYER_LOGIN" then
        playerGUID = UnitGUID("player")
    elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
        if playerGUID then OnCombatLog(...) end
    elseif event == "PLAYER_DEAD" then
        reportAt = GetTime() + 0.25   -- dar tiempo a que llegue el golpe final al registro
    end
end)

-- pequeno temporizador para el reporte
local timer = CreateFrame("Frame")
timer:SetScript("OnUpdate", function()
    if reportAt and GetTime() >= reportAt then
        reportAt = nil
        Report()
    end
end)

------------------------------------------------------------------------
-- Comandos: /qmm
------------------------------------------------------------------------
local function OnOff(v) return v and "|cff33ff33on|r" or "|cffff3333off|r" end

SLASH_ADDELINEQMM1 = "/qmm"
SLASH_ADDELINEQMM2 = "/quienmemato"
SlashCmdList.ADDELINEQMM = function(msg)
    local cmd = strlower(msg or "")
    if cmd == "test" then
        ShowBanner("Te mató |cff69ccf0Piploz|r (Mago)",
                   "con |cffffd100Explosión de Pirofrío|r  ·  45.231 de daño  ·  |cffff3333¡CRÍTICO!|r")
    elseif cmd == "mover" then
        DB.locked = not DB.locked; ApplySettings()
        if not DB.locked then
            ShowBanner("Arrastra este letrero", "escribe /qmm mover otra vez para bloquearlo")
            shownAt = GetTime() + 60
        end
        Print("letrero movible " .. OnOff(not DB.locked))
    elseif cmd == "chat" then
        DB.chat = not DB.chat; Print("aviso en el chat " .. OnOff(DB.chat))
    elseif cmd == "pantalla" then
        DB.screen = not DB.screen; Print("letrero en pantalla " .. OnOff(DB.screen))
    elseif cmd == "pvp" then
        DB.onlyPvP = not DB.onlyPvP; Print("solo en BG y arenas " .. OnOff(DB.onlyPvP))
    elseif cmd == "reset" then
        DB.point = nil; SetDefaultPoint(); Print("posición restablecida")
    else
        Print("comandos:")
        Print("  /qmm test - ver un ejemplo del letrero")
        Print("  /qmm mover - mover / bloquear el letrero")
        Print("  /qmm chat - aviso en el chat (" .. (DB.chat and "on" or "off") .. ")")
        Print("  /qmm pantalla - letrero en pantalla (" .. (DB.screen and "on" or "off") .. ")")
        Print("  /qmm pvp - solo en BG y arenas (" .. (DB.onlyPvP and "on" or "off") .. ")")
        Print("  /qmm reset - volver el letrero a su lugar")
    end
end

-- el addon ya cargo: inicializar ahora la configuracion del modulo
ev:GetScript("OnEvent")(ev, "ADDON_LOADED", ADDON_NAME)
end)
