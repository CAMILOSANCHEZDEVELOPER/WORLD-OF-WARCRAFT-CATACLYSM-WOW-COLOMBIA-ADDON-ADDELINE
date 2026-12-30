--[[
  Addeline Copiar del chat  -  by Camilo Andres Serrano Sanchez (Addeline)
  Cliente 4.3.4 (Interface 40300)

  El chat del WoW no deja seleccionar ni copiar texto. Este addon:

  1) Links: cualquier enlace que llegue al chat (https://..., www...,
     discord.gg/..., pagina.com/...) sale en AZUL. Le das clic y se abre un
     cuadrito con el enlace ya seleccionado: Ctrl+C y listo.

  2) Copiar cualquier cosa: cada ventana del chat tiene un boton pequeno
     arriba a la derecha (o /copiar). Abre los ultimos mensajes de esa
     ventana como texto normal: seleccionas con el mouse y Ctrl+C.
]]

Addeline.RegisterModule("Addeline_Copiar", "copiar", "Copiar del chat",
    "Links del chat en azul para copiarlos con un clic, y botón para copiar cualquier mensaje.", "/copiar",
function()

AddelineCopiarDB = AddelineCopiarDB or {}
local DB = AddelineCopiarDB
local defaults = { links = true, button = true, lines = 300 }
for k, v in pairs(defaults) do if DB[k] == nil then DB[k] = v end end

local FONT = "Fonts\\FRIZQT__.TTF"
local LINK_TYPE = "addeurl:"
local history = {}       -- [chat frame] = { lineas }

local function Print(m) DEFAULT_CHAT_FRAME:AddMessage("|cffcc66ffAddeline Copiar|r: " .. m) end

local function IsCombatLogFrame(frame)
    return (COMBATLOG and frame == COMBATLOG) or (IsCombatLog and IsCombatLog(frame))
end

------------------------------------------------------------------------
-- Deteccion de enlaces
------------------------------------------------------------------------
local TLD = { com = true, net = true, org = true, gg = true, co = true, io = true, me = true,
              tv = true, ly = true, es = true, mx = true, info = true, xyz = true, app = true }

local function IsURL(w)
    local l = w:lower()
    if l:find("^https?://.") or l:find("^www%.%w") then return true end
    if l:find("^discord%.gg/") or l:find("^discord%.com/") then return true end
    if l:find("^%d+%.%d+%.%d+%.%d+") then return true end                 -- IP
    local tld = l:match("^[%w%-]+%.[%w%-%.]-(%a+)/") or l:match("^[%w%-]+%.[%w%-%.]-(%a+)$")
    return tld and TLD[tld] or false
end

local function WrapWord(w)
    if w:find("|", 1, true) then return end         -- colores o enlaces: no tocar
    local core, tail = w:match("^(.-)([%.,;:!%?%)\"']*)$")
    if not core or #core < 4 or not IsURL(core) then return end
    return "|cff66ccff|H" .. LINK_TYPE .. core .. "|h[" .. core .. "]|h|r" .. tail
end

-- solo las partes de texto normal (no los enlaces de objetos, jugadores...)
local function Linkify(msg)
    if not msg:find("[%./]") then return msg end
    local out, pos = {}, 1
    while true do
        local s, e = msg:find("|H.-|h.-|h", pos)
        if not s then break end
        out[#out + 1] = (msg:sub(pos, s - 1):gsub("(%S+)", WrapWord))
        out[#out + 1] = msg:sub(s, e)
        pos = e + 1
    end
    out[#out + 1] = (msg:sub(pos):gsub("(%S+)", WrapWord))
    return table.concat(out)
end

-- texto limpio para copiar: sin colores, iconos ni codigos de enlace
local function Plain(msg)
    msg = msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    msg = msg:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("||", "|")
    return msg
end

------------------------------------------------------------------------
-- Ventana pequena con el enlace seleccionado
------------------------------------------------------------------------
local function Backdrop(fr, a)
    fr:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    fr:SetBackdropColor(0.03, 0.02, 0.06, a or 0.94)
    fr:SetBackdropBorderColor(0.55, 0.3, 0.8, 0.9)
end

local function CloseButton(parent, onClick)
    local close = CreateFrame("Button", nil, parent, "UIPanelCloseButton")
    close:SetSize(26, 26)
    close:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 3, 3)
    close:SetFrameLevel(parent:GetFrameLevel() + 10)
    close:SetScript("OnClick", onClick)
    return close
end

local urlBox
local function ShowURL(url)
    if not urlBox then
        urlBox = CreateFrame("Frame", "AddelineCopiarURL", UIParent)
        urlBox:SetSize(460, 74)
        urlBox:SetPoint("CENTER", 0, 120)
        urlBox:SetFrameStrata("DIALOG")
        urlBox:EnableMouse(true); urlBox:SetMovable(true); urlBox:SetClampedToScreen(true)
        urlBox:RegisterForDrag("LeftButton")
        urlBox:SetScript("OnDragStart", urlBox.StartMoving)
        urlBox:SetScript("OnDragStop", urlBox.StopMovingOrSizing)
        Backdrop(urlBox)
        tinsert(UISpecialFrames, "AddelineCopiarURL")
        local title = urlBox:CreateFontString(nil, "OVERLAY")
        title:SetFont(FONT, 11, "OUTLINE")
        title:SetPoint("TOPLEFT", 10, -8)
        title:SetText("|cffcc66ffCopiar enlace|r   |cffaaaaaaCtrl+C para copiar, Esc para cerrar|r")
        CloseButton(urlBox, function() urlBox:Hide() end)
        local eb = CreateFrame("EditBox", "AddelineCopiarURLText", urlBox, "InputBoxTemplate")
        eb:SetPoint("TOPLEFT", 16, -30); eb:SetPoint("TOPRIGHT", -12, -30)
        eb:SetHeight(22)
        eb:SetAutoFocus(false)
        eb:SetFontObject(ChatFontNormal)
        eb:SetScript("OnEscapePressed", function() urlBox:Hide() end)
        eb:SetScript("OnEnterPressed", function() urlBox:Hide() end)
        -- si lo cambias sin querer, vuelve a quedar el enlace completo
        eb:SetScript("OnTextChanged", function(self, user)
            if user then self:SetText(urlBox.url); self:HighlightText() end
        end)
        eb:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
        urlBox.eb = eb
        local hint = urlBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        hint:SetPoint("BOTTOMLEFT", 12, 8)
        hint:SetText("Luego lo pegas en el navegador o en Discord con Ctrl+V")
    end
    urlBox.url = url
    urlBox:Show()
    urlBox.eb:SetText(url)
    urlBox.eb:SetFocus()
    urlBox.eb:HighlightText()
    urlBox.eb:SetCursorPosition(0)
    urlBox.eb:HighlightText()
end

-- clic en un enlace azul: abre el cuadrito; los demas enlaces siguen igual
local origSetItemRef = SetItemRef
SetItemRef = function(link, text, button, chatFrame)
    if type(link) == "string" and link:sub(1, #LINK_TYPE) == LINK_TYPE then
        ShowURL(link:sub(#LINK_TYPE + 1))
        return
    end
    return origSetItemRef(link, text, button, chatFrame)
end

------------------------------------------------------------------------
-- Ventana para copiar los ultimos mensajes de una ventana del chat
------------------------------------------------------------------------
local copyFrame
local function BuildCopy()
    local f = CreateFrame("Frame", "AddelineCopiarFrame", UIParent)
    copyFrame = f
    f:SetSize(560, 360)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true); f:SetMovable(true); f:SetResizable(true); f:SetClampedToScreen(true)
    f:SetMinResize(320, 180)
    Backdrop(f)
    tinsert(UISpecialFrames, "AddelineCopiarFrame")

    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", 1, -1); header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(22)
    local hbg = header:CreateTexture(nil, "BACKGROUND")
    hbg:SetAllPoints(); hbg:SetTexture(0.35, 0.12, 0.5, 0.95)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() f:StartMoving() end)
    header:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
    f.title = header:CreateFontString(nil, "OVERLAY")
    f.title:SetFont(FONT, 11, "OUTLINE")
    f.title:SetPoint("LEFT", 6, 0)
    CloseButton(f, function() f:Hide() end)

    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", 10, -28)
    hint:SetText("Selecciona con el mouse lo que quieras y presiona |cffffd100Ctrl+C|r")

    local box = CreateFrame("Frame", nil, f)
    box:SetPoint("TOPLEFT", 8, -44); box:SetPoint("BOTTOMRIGHT", -8, 36)
    box:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    box:SetBackdropColor(0, 0, 0, 0.6)
    box:SetBackdropBorderColor(0.4, 0.4, 0.4, 0.8)

    local sf = CreateFrame("ScrollFrame", "AddelineCopiarScroll", box, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 6, -6); sf:SetPoint("BOTTOMRIGHT", -26, 6)
    f.sf = sf
    local eb = CreateFrame("EditBox", "AddelineCopiarText", sf)
    f.eb = eb
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(0)
    eb:SetFontObject(ChatFontNormal)
    eb:SetWidth(500)
    eb:SetScript("OnEscapePressed", function() f:Hide() end)
    -- solo lectura: si se escribe algo, vuelve el texto original
    eb:SetScript("OnTextChanged", function(self, user)
        if user and f.text then self:SetText(f.text) end
        if ScrollingEdit_OnTextChanged then ScrollingEdit_OnTextChanged(self, sf) end
    end)
    if ScrollingEdit_OnCursorChanged and ScrollingEdit_OnUpdate then
        eb:SetScript("OnCursorChanged", ScrollingEdit_OnCursorChanged)
        eb:SetScript("OnUpdate", function(self, e) ScrollingEdit_OnUpdate(self, e, sf) end)
    end
    sf:SetScrollChild(eb)
    box:EnableMouse(true)
    box:SetScript("OnMouseDown", function() eb:SetFocus() end)

    local all = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    all:SetSize(130, 22); all:SetPoint("BOTTOMLEFT", 8, 8)
    all:SetText("Seleccionar todo")
    all:SetScript("OnClick", function() eb:SetFocus(); eb:HighlightText() end)
    local cl = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    cl:SetSize(90, 22); cl:SetPoint("BOTTOMRIGHT", -24, 8)
    cl:SetText("Cerrar")
    cl:SetScript("OnClick", function() f:Hide() end)

    -- agarradera para cambiar el tamano
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", -1, 1)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function() f:StopMovingOrSizing() end)
    f:SetScript("OnSizeChanged", function(self, w) eb:SetWidth(w - 60) end)

    -- al abrir, bajar hasta el ultimo mensaje
    local wait = 0
    f:SetScript("OnUpdate", function(self, e)
        if not self.toBottom then return end
        wait = wait + e
        if wait > 0.05 then
            self.toBottom = nil; wait = 0
            sf:SetVerticalScroll(sf:GetVerticalScrollRange())
        end
    end)
end

local function FrameName(frame)
    local name = frame and frame.GetName and frame:GetName()
    local tab = name and _G[name .. "Tab"]
    local t = tab and tab.GetText and tab:GetText()
    return (t and t ~= "") and t or "Chat"
end

local function ShowCopy(frame)
    frame = frame or SELECTED_CHAT_FRAME or DEFAULT_CHAT_FRAME
    local lines = history[frame]
    if not lines or #lines == 0 then
        Print("todavía no hay mensajes guardados en esa ventana (se guardan desde que entraste)")
        return
    end
    if not copyFrame then BuildCopy() end
    local out = {}
    for i, l in ipairs(lines) do out[i] = Plain(l) end
    local text = table.concat(out, "\n")
    copyFrame.text = text
    copyFrame.title:SetText("|cffcc66ffCopiar del chat|r  |cffaaaaaa" .. FrameName(frame)
        .. "  (" .. #lines .. " mensajes)|r")
    copyFrame:Show()
    copyFrame.eb:SetText(text)
    copyFrame.eb:SetFocus()
    copyFrame.eb:SetCursorPosition(#text)
    copyFrame.toBottom = true
end

------------------------------------------------------------------------
-- Ganchos en cada ventana del chat
------------------------------------------------------------------------
local function AddButton(frame)
    if frame.addelineCopyBtn then return end
    local b = CreateFrame("Button", nil, frame)
    frame.addelineCopyBtn = b
    b:SetSize(16, 16)
    b:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    b:SetFrameLevel(frame:GetFrameLevel() + 5)
    b:SetNormalTexture("Interface\\Buttons\\UI-GuildButton-PublicNote-Up")
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetAlpha(0.35)
    b:SetScript("OnClick", function() ShowCopy(frame) end)
    b:SetScript("OnEnter", function(self)
        self:SetAlpha(1)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Copiar el chat", 1, 1, 1)
        GameTooltip:AddLine("Abre los últimos mensajes de esta ventana\npara seleccionarlos y copiarlos con Ctrl+C", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self) self:SetAlpha(0.35); GameTooltip:Hide() end)
    if not DB.button then b:Hide() end
end

local function Hook(frame)
    if not frame or frame.addelineCopiarHooked or type(frame.AddMessage) ~= "function" then return end
    frame.addelineCopiarHooked = true
    history[frame] = history[frame] or {}
    local orig = frame.AddMessage
    frame.AddMessage = function(self, msg, ...)
        if type(msg) == "string" and msg ~= "" then
            if DB.links and not IsCombatLogFrame(self) then msg = Linkify(msg) end
            local h = history[self]
            h[#h + 1] = msg
            if #h > DB.lines then table.remove(h, 1) end
        end
        return orig(self, msg, ...)
    end
    AddButton(frame)
end

local function HookAll()
    for i = 1, (NUM_CHAT_WINDOWS or 10) do Hook(_G["ChatFrame" .. i]) end
    if CHAT_FRAMES then
        for _, name in ipairs(CHAT_FRAMES) do Hook(_G[name]) end
    end
end
HookAll()

if FCF_OpenTemporaryWindow then hooksecurefunc("FCF_OpenTemporaryWindow", HookAll) end
if FCF_OpenNewWindow then hooksecurefunc("FCF_OpenNewWindow", HookAll) end
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", HookAll)

------------------------------------------------------------------------
-- Comandos: /copiar
------------------------------------------------------------------------
local function OnOff(v) return v and "|cff33ff33on|r" or "|cffff3333off|r" end
SLASH_ADDELINECOPIAR1 = "/copiar"
SLASH_ADDELINECOPIAR2 = "/copy"
SlashCmdList.ADDELINECOPIAR = function(msg)
    local cmd = strlower(strtrim(msg or ""))
    if cmd == "" then
        ShowCopy()
    elseif cmd == "enlaces" or cmd == "links" then
        DB.links = not DB.links; Print("enlaces en azul para copiar " .. OnOff(DB.links))
    elseif cmd == "boton" or cmd == "botón" then
        DB.button = not DB.button
        for frame in pairs(history) do
            if frame.addelineCopyBtn then
                if DB.button then frame.addelineCopyBtn:Show() else frame.addelineCopyBtn:Hide() end
            end
        end
        Print("botón de copiar en las ventanas del chat " .. OnOff(DB.button))
    elseif cmd == "prueba" or cmd == "test" then
        DEFAULT_CHAT_FRAME:AddMessage("Prueba de Addeline Copiar: discord.gg/ejemplo  y  https://www.google.com")
    else
        Print("comandos:")
        Print("  /copiar - copiar los mensajes de la ventana del chat que estás viendo")
        Print("  /copiar enlaces - links en azul para copiar con un clic (" .. (DB.links and "on" or "off") .. ")")
        Print("  /copiar boton - botón pequeño en cada ventana del chat (" .. (DB.button and "on" or "off") .. ")")
        Print("  /copiar prueba - ver un ejemplo de enlace")
    end
end

end)
