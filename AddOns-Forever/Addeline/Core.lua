--[[
  Addeline - Nucleo para WoW Forever  -  by Camilo Andres Serrano Sanchez (Addeline)
  Shaman Draenei Alianza - WhatsApp +57 320 941 5494
  World of Warcraft: Forever (1.60.1, Interface 16001)

  Cada caracteristica es un addon aparte (carpetas Addeline_*), asi aparecen
  por separado en la lista de Accesorios y se activan / desactivan ahi, como
  DBM. Todas necesitan este nucleo (carpeta "Addeline"), que muestra
  el panel /addeline y deja cambiar los mensajes del chat de forma segura.
]]

Addeline = Addeline or {}
local A = Addeline
A.modules = A.modules or {}
A.byAddon = A.byAddon or {}
A.version = "2.3 (Forever)"

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffcc66ffAddeline|r: " .. tostring(msg))
end
A.Print = Print

-- Cada addon Addeline_* se registra aqui. Su funcion init se ejecuta cuando
-- termina de cargar ESE addon (ya con su configuracion guardada disponible).
function A.RegisterModule(addon, key, title, desc, cmd, init)
    local m = { addon = addon, key = key, title = title, desc = desc, cmd = cmd, init = init }
    A.modules[#A.modules + 1] = m
    A.byAddon[addon] = m
end

------------------------------------------------------------------------
-- Panel informativo (Esc > Interfaz > AddOns > Addeline)
------------------------------------------------------------------------
local panel, category

local function BuildPanel()
    panel = CreateFrame("Frame", "AddelineOptionsPanel", UIParent)
    panel.name = "Addeline"

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("|cffcc66ffAddeline|r  v" .. A.version)

    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetText("by Addeline - Shaman Draenei Alianza - WhatsApp +57 320 941 5494")

    local hint = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    hint:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -10)
    hint:SetJustifyH("LEFT")
    hint:SetText("Cada parte se activa o desactiva en la lista de Accesorios (pantalla de personajes),\n"
        .. "donde aparecen como <Addeline> Hora en el chat, <Addeline> Copiar del chat, etc.")

    local y = -90
    table.sort(A.modules, function(a, b) return a.title < b.title end)
    for _, m in ipairs(A.modules) do
        local name = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        name:SetPoint("TOPLEFT", 20, y)
        name:SetText((m.loaded and "|cff33ff33[activo]|r  " or "|cffff4444[error]|r  ") .. m.title
            .. (m.cmd and ("   |cff999999" .. m.cmd .. "|r") or ""))
        local d = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        d:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -2)
        d:SetText(m.desc)
        y = y - 38
    end
    if #A.modules == 0 then
        local none = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        none:SetPoint("TOPLEFT", 20, y)
        none:SetText("No hay ninguna parte de Addeline activada.")
    end

    category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
    Settings.RegisterAddOnCategory(category)
end

local function OpenPanel()
    if InCombatLockdown() then
        Print("no se puede abrir el panel en combate; usa |cffffd100/addeline lista|r")
        return
    end
    Settings.OpenToCategory(category:GetID())
end

------------------------------------------------------------------------
-- Cambios en los mensajes del chat (los usan Hora y Copiar)
--
-- No se reemplaza AddMessage: eso contamina el codigo del chat de Blizzard y
-- provoca errores con los mensajes protegidos. Se espera a que el mensaje ya
-- este en la ventana y se cambia con TransformMessages, que es la funcion
-- que el juego ofrece a los addons para eso.
------------------------------------------------------------------------
local transforms = {}

-- fn(msg, frame) devuelve el texto nuevo. order: el menor va primero
function A.AddChatTransform(order, fn)
    transforms[#transforms + 1] = { order = order, fn = fn }
    table.sort(transforms, function(a, b) return a.order < b.order end)
end

-- dentro de combate / instancias el juego puede proteger un mensaje: no se
-- puede leer ni comparar, asi que se deja como llego
function A.CanRead(value)
    return canaccessvalue == nil or canaccessvalue(value)
end

-- el juego no deja que los addons escriban en el chat durante una BG activa
function A.ChatLocked()
    return C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() or false
end

-- canales numerados (La Fonda, General...) siempre piden un clic del jugador;
-- Decir y Gritar tambien, salvo dentro de una instancia
function A.NeedsClick(chatType)
    return chatType == "CHANNEL" or ((chatType == "SAY" or chatType == "YELL") and not IsInInstance())
end

function A.Send(msg, chatType, target)
    C_ChatInfo.SendChatMessage(msg, chatType, nil, target)
end

-- menu contextual: { text, isTitle, disabled, checked, func }
function A.Menu(owner, list)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        for _, e in ipairs(list) do
            if e.isTitle then root:CreateTitle(e.text)
            elseif e.checked ~= nil then root:CreateRadio(e.text, function() return e.checked end, e.func)
            else
                local b = root:CreateButton(e.text, e.func or function() end)
                if e.disabled then b:SetEnabled(false) end
            end
        end
    end)
end

local function OnMessage(frame, msg)
    if not A.CanRead(msg) or type(msg) ~= "string" or msg == "" then return end
    local new = msg
    for _, t in ipairs(transforms) do new = t.fn(new, frame) end
    if new == msg then return end
    frame:TransformMessages(
        function(m) return A.CanRead(m) and m == msg end,
        function(_, ...) return new, ... end)
end

local hooked = {}
A.chatFrames = hooked
local onHook = {}

-- fn(frame) se llama una vez por cada ventana del chat, tambien las futuras
function A.ForEachChatFrame(fn)
    onHook[#onHook + 1] = fn
    for frame in pairs(hooked) do fn(frame) end
end

local function HookFrame(frame)
    if not frame or hooked[frame] or not frame.TransformMessages then return end
    hooked[frame] = true
    hooksecurefunc(frame, "AddMessage", OnMessage)
    for _, fn in ipairs(onHook) do fn(frame) end
end

local function HookAll()
    for _, name in ipairs(CHAT_FRAMES) do HookFrame(_G[name]) end
end
HookAll()
hooksecurefunc("FCF_OpenTemporaryWindow", HookAll)
hooksecurefunc("FCF_OpenNewWindow", HookAll)

------------------------------------------------------------------------
-- Arranque
------------------------------------------------------------------------
local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "PLAYER_LOGIN" then
        HookAll()
        BuildPanel()
        return
    end
    if name == "Addeline" then
        AddelineDB = AddelineDB or {}
        return
    end
    local m = A.byAddon[name]
    if m and not m.loaded then
        local ok, err = pcall(m.init)
        if ok then m.loaded = true
        else Print("|cffff4444error en " .. m.title .. ":|r " .. tostring(err)) end
    end
end)

SLASH_ADDELINE1 = "/addeline"
SlashCmdList.ADDELINE = function(msg)
    msg = strlower(msg or "")
    if msg == "lista" then
        for _, m in ipairs(A.modules) do
            Print(("%s %s  %s"):format(m.loaded and "|cff33ff33[activo]|r" or "|cffff4444[error]|r",
                m.title, m.cmd or ""))
        end
    elseif panel then
        OpenPanel()
    end
end
