Addeline.RegisterModule("Addeline_Tiempos", "tiempos", "Tiempos sobre poderes", "Segundos restantes encima de tus poderes en recarga.", "/tiempos", function()
--[[
  Addeline Tiempos  -  by Camilo Andres Serrano Sanchez (Addeline)
  Cliente 4.3.4 (Interface 40300)

  Escribe el tiempo restante encima de cada poder en recarga, conservando la
  espiral de Blizzard y dejando ver el icono:

     mas de 1 minuto   ->  "1m 20"   blanco
     de 6 a 59 s       ->  "45"      amarillo
     menos de 6 s      ->  "5.4"     rojo

  La recarga global (1.5 s) no muestra numero, para que no parpadee todo.
]]

local ADDON_NAME = "Addeline"

local defaults = {
    scale       = 0.45,  -- tamano de letra relativo al boton
    minDuration = 2.0,   -- ignora recargas mas cortas (recarga global)
    minSize     = 20,    -- no escribe en iconos mas pequenos que esto
}

local DB
local active = {}        -- overlays con tiempo corriendo

local FONT = "Fonts\\FRIZQT__.TTF"
local floor, ceil = math.floor, math.ceil

------------------------------------------------------------------------
-- Overlay de texto sobre cada Cooldown
------------------------------------------------------------------------
local function GetOverlay(cd)
    local o = cd.addelineTiempo
    if o then return o end
    o = CreateFrame("Frame", nil, cd)
    o:SetAllPoints(cd)
    o:SetFrameLevel(cd:GetFrameLevel() + 5)
    local fs = o:CreateFontString(nil, "OVERLAY")
    fs:SetPoint("CENTER", 1, 0)
    fs:SetFont(FONT, 14, "OUTLINE")
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetShadowOffset(1, -1)
    o.fs = fs
    o.fontSize = 14
    cd.addelineTiempo = o
    return o
end

local function OnSetCooldown(cd, start, duration)
    if not DB or cd.noCooldownCount then return end
    if start and duration and start > 0 and duration >= DB.minDuration then
        local o = GetOverlay(cd)
        o.start, o.duration = start, duration
        o:SetFrameLevel(cd:GetFrameLevel() + 5)
        o:Show()
        active[o] = true
    else
        local o = cd.addelineTiempo
        if o then o:Hide(); active[o] = nil end
    end
end

-- Todas las espirales de recarga del juego comparten estos metodos
local cooldownMethods = getmetatable(ActionButton1Cooldown).__index
hooksecurefunc(cooldownMethods, "SetCooldown", OnSetCooldown)

------------------------------------------------------------------------
-- Actualizacion del texto
------------------------------------------------------------------------
local function SetFontSize(o, size)
    if o.fontSize ~= size then
        o.fontSize = size
        o.fs:SetFont(FONT, size, "OUTLINE")
    end
end

local acc = 0
local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function(self, e)
    acc = acc + e
    if acc < 0.05 then return end
    acc = 0
    local now = GetTime()
    for o in pairs(active) do
        local rem = o.start + o.duration - now
        if rem <= 0 then
            o:Hide()
            active[o] = nil
        elseif o:IsVisible() then
            local w = o:GetWidth()
            if not w or w < DB.minSize then
                o.fs:SetText("")
            else
                local base = floor(w * DB.scale + 0.5)
                if rem >= 3600 then
                    SetFontSize(o, floor(base * 0.85))
                    o.fs:SetText(("%dh"):format(ceil(rem / 3600)))
                    o.fs:SetTextColor(0.85, 0.85, 0.85)
                elseif rem >= 60 then
                    SetFontSize(o, floor(base * 0.75))
                    o.fs:SetText(("%dm %02d"):format(floor(rem / 60), floor(rem % 60)))
                    o.fs:SetTextColor(1, 1, 1)
                elseif rem >= 6 then
                    SetFontSize(o, base)
                    o.fs:SetText(("%d"):format(ceil(rem)))
                    o.fs:SetTextColor(1, 0.85, 0.1)
                else
                    SetFontSize(o, floor(base * 1.05))
                    o.fs:SetText(("%.1f"):format(rem))
                    o.fs:SetTextColor(1, 0.25, 0.25)
                end
            end
        end
    end
end)

------------------------------------------------------------------------
-- Carga y comandos: /tiempos
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(self, event, name)
    if name ~= ADDON_NAME then return end
    AddelineTiemposDB = AddelineTiemposDB or {}
    DB = AddelineTiemposDB
    for k, v in pairs(defaults) do if DB[k] == nil then DB[k] = v end end
    self:UnregisterEvent("ADDON_LOADED")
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
        for o in pairs(active) do o.fontSize = nil end
        Print(("tamaño de letra: %.2f"):format(DB.scale))
    elseif cmd == "minimo" and n and n >= 0 and n <= 30 then
        DB.minDuration = n
        Print(("solo recargas de %.1f s o más"):format(DB.minDuration))
    else
        Print("comandos:")
        Print(("  /tiempos letra <0.2-0.8> - tamaño de los números (actual %.2f)"):format(DB.scale))
        Print(("  /tiempos minimo <seg> - ignorar recargas más cortas (actual %.1f)"):format(DB.minDuration))
    end
end

-- el addon ya cargo: inicializar ahora la configuracion del modulo
ev:GetScript("OnEvent")(ev, "ADDON_LOADED", ADDON_NAME)
end)
