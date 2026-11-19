--[[
  Addeline PvP - Nucleo  -  by Camilo Andres Serrano Sanchez (Addeline)
  Shaman Draenei Alianza - WhatsApp +57 320 941 5494
  Cliente 4.3.4 (Interface 40300)

  Cada caracteristica es un addon aparte (carpetas Addeline_*), asi aparecen
  por separado en la lista de Accesorios y se activan / desactivan ahi, como
  DBM. Todas necesitan este nucleo (carpeta "Addeline"), que guarda los
  iconos y muestra el panel /addeline.
]]

Addeline = Addeline or {}
local A = Addeline
A.modules = A.modules or {}
A.byAddon = A.byAddon or {}
A.version = "2.1"

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffcc66ffAddeline PvP|r: " .. tostring(msg))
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
-- Panel informativo (Esc > Interfaz > AddOns > Addeline PvP)
------------------------------------------------------------------------
local panel

local function BuildPanel()
    panel = CreateFrame("Frame", "AddelineOptionsPanel", UIParent)
    panel.name = "Addeline PvP"

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("|cffcc66ffAddeline|r PvP  v" .. A.version)

    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetText("by Addeline - Shaman Draenei Alianza - WhatsApp +57 320 941 5494")

    local hint = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    hint:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -10)
    hint:SetJustifyH("LEFT")
    hint:SetText("Cada parte se activa o desactiva en la lista de Accesorios (pantalla de personajes),\n"
        .. "donde aparecen como <Addeline> Revive, <Addeline> Tiempos, etc.")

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

    InterfaceOptions_AddCategory(panel)
end

local function OpenPanel()
    -- en 4.3 hay que llamarlo dos veces para que abra la categoria correcta
    InterfaceOptionsFrame_OpenToCategory(panel)
    InterfaceOptionsFrame_OpenToCategory(panel)
end

------------------------------------------------------------------------
-- Arranque
------------------------------------------------------------------------
local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "PLAYER_LOGIN" then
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
