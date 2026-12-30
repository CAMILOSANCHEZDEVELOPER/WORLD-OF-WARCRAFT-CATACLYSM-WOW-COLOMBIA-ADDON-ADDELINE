--[[
  Addeline Hora en el chat  -  by Camilo Andres Serrano Sanchez (Addeline)

  Pone la hora (la de tu PC) a cada mensaje, en TODAS las ventanas del chat:
  General, Registro de combate, susurros en ventana aparte, etc.

     [Comercio] [21:40] [Fulano]: vendo...
     [21:40] [Fulano] susurra: hola

  Por defecto la hora va al lado del nombre; si el mensaje no tiene nombre
  (sistema, registro de combate) va al inicio de la linea.
  Comandos: /hora
]]

Addeline.RegisterModule("Addeline_Hora", "hora", "Hora en el chat",
    "Pone la hora a cada mensaje en todas las ventanas del chat.", "/hora",
function()

AddelineHoraDB = AddelineHoraDB or {}
local DB = AddelineHoraDB
local defaults = { enabled = true, seconds = false, h12 = false, pos = "nombre",
                   combatSeconds = true }
for k, v in pairs(defaults) do if DB[k] == nil then DB[k] = v end end

local function Print(m) DEFAULT_CHAT_FRAME:AddMessage("|cffcc66ffAddeline Hora|r: " .. m) end

local function IsCombatLogFrame(frame)
    return (COMBATLOG and frame == COMBATLOG) or (IsCombatLog and IsCombatLog(frame))
end

local function Stamp(frame)
    local secs = DB.seconds or (DB.combatSeconds and IsCombatLogFrame(frame))
    local fmt
    if DB.h12 then fmt = secs and "%I:%M:%S" or "%I:%M"
    else fmt = secs and "%H:%M:%S" or "%H:%M" end
    local t = date(fmt)
    if DB.h12 then
        t = t:gsub("^0", "") .. (tonumber(date("%H")) < 12 and "am" or "pm")
    end
    return "|cff999999[" .. t .. "]|r"
end

local function AddStamp(frame, msg)
    local ts = Stamp(frame)
    if DB.pos == "nombre" then
        -- justo antes del enlace del nombre (jugador o amigo Battle.net)
        local s = msg:find("|Hplayer:", 1, true) or msg:find("|HBNplayer:", 1, true)
        if s then return msg:sub(1, s - 1) .. ts .. " " .. msg:sub(s) end
    end
    return ts .. " " .. msg
end

local function Hook(frame)
    if not frame or frame.addelineHoraHooked or type(frame.AddMessage) ~= "function" then return end
    frame.addelineHoraHooked = true
    local orig = frame.AddMessage
    frame.AddMessage = function(self, msg, ...)
        if DB.enabled and type(msg) == "string" and msg ~= "" then
            -- si la hora propia de Blizzard esta activada, no la repetimos
            -- (el registro de combate no la tiene, ahi siempre se pone)
            if IsCombatLogFrame(self) or not CHAT_TIMESTAMP_FORMAT then
                msg = AddStamp(self, msg)
            end
        end
        return orig(self, msg, ...)
    end
end

local function HookAll()
    for i = 1, (NUM_CHAT_WINDOWS or 10) do Hook(_G["ChatFrame" .. i]) end
    if CHAT_FRAMES then
        for _, name in ipairs(CHAT_FRAMES) do Hook(_G[name]) end
    end
end
HookAll()

-- ventanas nuevas (susurros en ventana aparte, etc.)
if FCF_OpenTemporaryWindow then hooksecurefunc("FCF_OpenTemporaryWindow", HookAll) end
if FCF_OpenNewWindow then hooksecurefunc("FCF_OpenNewWindow", HookAll) end
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("ADDON_LOADED")   -- el registro de combate carga aparte
ev:SetScript("OnEvent", HookAll)

------------------------------------------------------------------------
-- Comandos: /hora
------------------------------------------------------------------------
local function OnOff(v) return v and "|cff33ff33on|r" or "|cffff3333off|r" end
SLASH_ADDELINEHORA1 = "/hora"
SLASH_ADDELINEHORA2 = "/chathora"
SlashCmdList.ADDELINEHORA = function(msg)
    local cmd = strlower(msg or "")
    if cmd == "on" or cmd == "off" then
        DB.enabled = (cmd == "on"); Print("hora en el chat " .. OnOff(DB.enabled))
    elseif cmd == "segundos" then
        DB.seconds = not DB.seconds; Print("segundos en todas las ventanas " .. OnOff(DB.seconds))
    elseif cmd == "combate" then
        DB.combatSeconds = not DB.combatSeconds
        Print("segundos en el registro de combate " .. OnOff(DB.combatSeconds))
    elseif cmd == "12h" or cmd == "24h" then
        DB.h12 = (cmd == "12h"); Print("formato " .. (DB.h12 and "12 horas (9:40pm)" or "24 horas (21:40)"))
    elseif cmd == "nombre" or cmd == "inicio" then
        DB.pos = cmd
        Print(cmd == "nombre" and "la hora va al lado del nombre" or "la hora va al inicio de la línea")
    elseif cmd == "prueba" or cmd == "test" then
        DEFAULT_CHAT_FRAME:AddMessage("mensaje de prueba de Addeline Hora")
    else
        Print("comandos:   (ahora: " .. OnOff(DB.enabled) .. ", " .. (DB.h12 and "12h" or "24h")
            .. ", hora al " .. (DB.pos == "nombre" and "lado del nombre" or "inicio") .. ")")
        Print("  /hora on | off - activar / desactivar")
        Print("  /hora 24h | 12h - formato 21:40 o 9:40pm")
        Print("  /hora segundos - mostrar segundos en todo el chat (" .. (DB.seconds and "on" or "off") .. ")")
        Print("  /hora combate - segundos en el registro de combate (" .. (DB.combatSeconds and "on" or "off") .. ")")
        Print("  /hora nombre | inicio - la hora al lado del nombre o al inicio de la línea")
        if CHAT_TIMESTAMP_FORMAT then
            Print("  |cffffd100ojo:|r tienes activada la hora de Blizzard (Interfaz > Social); se usa esa en el chat normal.")
        end
    end
end

end)
