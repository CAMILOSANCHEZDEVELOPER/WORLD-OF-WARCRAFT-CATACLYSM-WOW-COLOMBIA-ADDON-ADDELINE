Addeline.RegisterModule("Addeline_Tiempos", "tiempos", "Tiempos sobre poderes", "Segundos restantes encima de tus poderes en recarga.", "/tiempos", function()
--[[
  Addeline Tiempos  -  by Camilo Andres Serrano Sanchez (Addeline)
  World of Warcraft: Forever (Interface 16001)

  Escribe el tiempo restante encima de cada poder de tus barras de accion.
  En combate el juego protege las recargas: el addon no puede leerlas, pero si
  mostrarlas. Por eso texto y color los calculan los objetos de duracion del
  propio juego:

     mas de 1 minuto   ->  "2m"      blanco
     de 6 a 59 s       ->  "45"      amarillo
     menos de 6 s      ->  "5.4"     rojo

  La recarga global (1.5 s) no muestra numero, para que no parpadee todo.
]]

local ADDON_NAME = "Addeline"

local defaults = {
    scale       = 0.45,  -- tamano de letra relativo al boton
    minDuration = 2.0,   -- ignora recargas mas cortas (recarga global)
    castbar     = true,  -- segundos que faltan en tu barra de casteo
    castOthers  = true,  -- tambien en la barra de casteo del objetivo y del foco
}

local DB

local FONT = "Fonts\\FRIZQT__.TTF"
local floor = math.floor

------------------------------------------------------------------------
-- Formato y color (los aplica el juego, sirven tambien con tiempos protegidos)
------------------------------------------------------------------------
local UP = Enum.NumericRuleFormatRounding.Up
local fmt = C_StringUtil.CreateNumericRuleFormatter()
fmt:SetBreakpoints({
    { threshold = 0,    format = "%.1f" },
    { threshold = 6,    format = "%.0f", step = 1, rounding = UP },
    { threshold = 60,   format = "%.0fm", components = { { div = 60, step = 1, rounding = UP } } },
    { threshold = 3600, format = "%.0fh", components = { { div = 3600, step = 1, rounding = UP } } },
})
local castFmt = C_StringUtil.CreateNumericRuleFormatter()
castFmt:SetBreakpoints({ { threshold = 0, format = "%.1f" }, { threshold = 10, format = "%.0f" } })

local colors = C_CurveUtil.CreateColorCurve()
colors:SetType(Enum.LuaCurveType.Step)
colors:AddPoint(0,    CreateColor(1, 0.25, 0.25, 0))      -- terminado: invisible
colors:AddPoint(0.05, CreateColor(1, 0.25, 0.25, 1))      -- menos de 6 s: rojo
colors:AddPoint(6,    CreateColor(1, 0.85, 0.1, 1))       -- segundos: amarillo
colors:AddPoint(60,   CreateColor(1, 1, 1, 1))            -- minutos: blanco

-- recargas mas cortas que DB.minDuration no se muestran
local minCurve
local function BuildMinCurve()
    minCurve = C_CurveUtil.CreateCurve()
    minCurve:SetType(Enum.LuaCurveType.Step)
    minCurve:AddPoint(0, 0)
    minCurve:AddPoint(math.max(DB.minDuration, 0.01), 1)
end

------------------------------------------------------------------------
-- Barras de accion
------------------------------------------------------------------------
local BAR_PREFIXES = { "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
                       "MultiBarRightButton", "MultiBarLeftButton",
                       "MultiBar5Button", "MultiBar6Button", "MultiBar7Button" }
local overlays = {}      -- [boton] = overlay

local function NewOverlay(b)
    local o = CreateFrame("Frame", nil, b)
    o:SetAllPoints(b)
    o:SetFrameLevel(b:GetFrameLevel() + 6)
    local fs = o:CreateFontString(nil, "OVERLAY")
    fs:SetPoint("CENTER", 1, 0)
    fs:SetFont(FONT, 14, "OUTLINE")
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetShadowOffset(1, -1)
    o.fs, o.fontSize = fs, 14
    o:Hide()
    return o
end

for _, pre in ipairs(BAR_PREFIXES) do
    for i = 1, 12 do
        local b = _G[pre .. i]
        if b then overlays[b] = NewOverlay(b) end
    end
end

-- si el numero propio del juego esta activado saldria doble: se deja solo este
local function HideNative()
    for b in pairs(overlays) do
        if b.cooldown then b.cooldown:SetHideCountdownNumbers(true) end
    end
end

local function UpdateButton(b, o)
    local slot = b.action
    if not b:IsVisible() or not slot or not C_ActionBar.HasAction(slot) then o:Hide() return end
    -- isActive nunca viene protegido; con "true" se ignora la recarga global
    local info = C_ActionBar.GetActionCooldown(slot)
    local dur = info and info.isActive and C_ActionBar.GetActionCooldownDuration(slot, true)
    if not dur then o:Hide() return end
    local size = floor(b:GetWidth() * DB.scale + 0.5)
    if o.fontSize ~= size then
        o.fontSize = size
        o.fs:SetFont(FONT, size, "OUTLINE")
    end
    o.fs:SetText(dur:FormatRemainingDuration(fmt))
    o.fs:SetTextColor(dur:EvaluateRemainingDuration(colors):GetRGBA())
    o:SetAlpha(dur:EvaluateTotalDuration(minCurve))
    o:Show()
end

local scanAcc = 0
local scanner = CreateFrame("Frame")
scanner:SetScript("OnUpdate", function(self, e)
    scanAcc = scanAcc + e
    if scanAcc < 0.1 or not DB then return end
    scanAcc = 0
    for b, o in pairs(overlays) do UpdateButton(b, o) end
end)

------------------------------------------------------------------------
-- Barra de casteo: "Descarga de relampagos  1.3" en la tuya; en las del
-- objetivo y el foco, los segundos a la derecha
------------------------------------------------------------------------
local function CastDuration(unit)
    -- en PvP el juego puede negar los casteos del rival: entonces no sale nada
    local ok, dur = pcall(UnitCastingDuration, unit)
    if ok and dur then return dur end
    ok, dur = pcall(UnitChannelDuration, unit)
    if ok then return dur end
end

local function HookCastBar(bar, unit, mine)
    if not bar or not bar.Text then return end
    local fs = bar:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FONT, mine and 12 or 9, "OUTLINE")
    fs:SetTextColor(1, 0.82, 0)
    fs:SetPoint("RIGHT", -4, mine and 0 or 1)
    bar:HookScript("OnUpdate", function()
        fs:SetText("")
        if not DB or not DB.castbar or (not mine and not DB.castOthers) then return end
        if mine then
            local name, _, _, _, ends = UnitCastingInfo("player")
            if not Addeline.CanRead(name) then name = nil
            elseif not name then name, _, _, _, ends = UnitChannelInfo("player") end
            if Addeline.CanRead(name) and name and Addeline.CanRead(ends) then
                local left = ends / 1000 - GetTime()
                if left < 0 then return end   -- deja "Interrumpido", "Fallido", etc.
                bar.Text:SetText(name .. "  |cffffd100" .. (left >= 10 and "%d" or "%.1f"):format(left) .. "|r")
                return
            end
        end
        local dur = CastDuration(unit)
        if dur then fs:SetText(dur:FormatRemainingDuration(castFmt)) end
    end)
end
HookCastBar(PlayerCastingBarFrame, "player", true)
HookCastBar(TargetFrameSpellBar, "target", false)
HookCastBar(FocusFrameSpellBar, "focus", false)

------------------------------------------------------------------------
-- Carga y comandos: /tiempos
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(self, event, name)
    if event == "CVAR_UPDATE" then
        if name == "countdownForCooldowns" then C_Timer.After(0, HideNative) end
        return
    end
    if name ~= ADDON_NAME then return end
    AddelineTiemposDB = AddelineTiemposDB or {}
    DB = AddelineTiemposDB
    for k, v in pairs(defaults) do if DB[k] == nil then DB[k] = v end end
    self:UnregisterEvent("ADDON_LOADED")
    BuildMinCurve()
    HideNative()
    self:RegisterEvent("CVAR_UPDATE")
end)

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffcc66ffAddeline Tiempos|r: " .. msg)
end

SLASH_ADDELINETIEMPOS1 = "/tiempos"
SlashCmdList.ADDELINETIEMPOS = function(msg)
    local cmd, arg = strsplit(" ", strlower(msg or ""))
    local n = tonumber(arg)
    if cmd == "letra" and n and n >= 0.2 and n <= 0.8 then
        DB.scale = n
        Print(("tamaño de letra: %.2f"):format(DB.scale))
    elseif cmd == "minimo" and n and n >= 0 and n <= 30 then
        DB.minDuration = n
        BuildMinCurve()
        Print(("solo recargas de %.1f s o más"):format(DB.minDuration))
    elseif cmd == "casteo" then
        DB.castbar = not DB.castbar
        Print("segundos en la barra de casteo " .. (DB.castbar and "|cff33ff33on|r" or "|cffff3333off|r"))
    elseif cmd == "casteootros" then
        DB.castOthers = not DB.castOthers
        Print("segundos en la barra de casteo del objetivo y del foco " .. (DB.castOthers and "|cff33ff33on|r" or "|cffff3333off|r"))
    else
        Print("comandos:")
        Print("  /tiempos casteo - segundos en tu barra de casteo (" .. (DB.castbar and "on" or "off") .. ")")
        Print("  /tiempos casteootros - también en la del objetivo y el foco (" .. (DB.castOthers and "on" or "off") .. ")")
        Print(("  /tiempos letra <0.2-0.8> - tamaño de los números (actual %.2f)"):format(DB.scale))
        Print(("  /tiempos minimo <seg> - ignorar recargas más cortas (actual %.1f)"):format(DB.minDuration))
    end
end

-- el addon ya cargo: inicializar ahora la configuracion del modulo
ev:GetScript("OnEvent")(ev, "ADDON_LOADED", ADDON_NAME)
end)
