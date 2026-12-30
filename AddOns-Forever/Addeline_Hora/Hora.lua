--[[
  Addeline Hora en el chat  -  by Camilo Andres Serrano Sanchez (Addeline)

  Version para World of Warcraft: Forever (Interface 16001)

  Pone la hora (la de tu PC) a cada mensaje, en TODAS las ventanas del chat:
  General, Registro de combate, susurros en ventana aparte, etc.

     [Comercio] [21:40] [Fulano]: vendo...
     [21:40] [Fulano] susurra: hola

  Por defecto la hora va al lado del nombre; si el mensaje no tiene nombre
  (sistema, registro de combate) va al inicio de la linea.
  Los mensajes que el juego protege (en combate / instancias) quedan sin hora:
  los addons no pueden leerlos.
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
    return IsCombatLog(frame)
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

-- hora propia del juego (Opciones > Social): si esta activada no se repite
local function BlizzardStamp() return ChatFrameUtil.GetTimestampFormat() ~= nil end

Addeline.AddChatTransform(20, function(msg, frame)
    if not DB.enabled then return msg end
    -- un susurro que pasa a su propia ventana ya trae la hora puesta
    if msg:find("|cff999999%[%d%d?:%d%d") then return msg end
    if BlizzardStamp() and not IsCombatLogFrame(frame) then return msg end
    return AddStamp(frame, msg)
end)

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
        if BlizzardStamp() then
            Print("  |cffffd100ojo:|r tienes activada la hora del juego (Opciones > Social); se usa esa en el chat normal.")
        end
    end
end

end)
