--[[
  Addeline Mensajes programados  -  by Camilo Andres Serrano Sanchez (Addeline)
  Parte de <Addeline> Recount.  World of Warcraft: Forever (Interface 16001)

  Ventana para escribir un mensaje (hasta 255 caracteres, lo maximo que deja
  el chat) y mandarlo a uno o varios canales a la vez:
     La Fonda, General, Comercio, Hermandad, Grupo, Banda, Campo de batalla,
     Gritar, Decir, u otro canal por su nombre.

  Se puede enviar ya, o programarlo: repetir cada N minutos, cuantas veces
  (0 = sin parar) y opcionalmente empezar a una hora (HH:MM).
  Entre canal y canal espera 1.5 s para no chocar con el antispam.

  Forever solo deja que un addon escriba en canales (La Fonda, General,
  Comercio), Decir y Gritar cuando el jugador hace clic. Al llegar la hora, esos
  quedan listos y la pastilla cambia a "Enviar": un clic por mensaje.
  Hermandad, Grupo, Banda y Campo de batalla salen solos.

  Abrir: boton de carta en la ventana del medidor, o /mensajes
]]

local floor, ceil = math.floor, math.ceil
local MAX_LEN   = 255    -- lo maximo que acepta SendChatMessage
local MAX_SCHED = 6      -- mensajes programados a la vez
local GAP       = 1.5    -- segundos entre envio y envio (antispam)
local FONT      = "Fonts\\FRIZQT__.TTF"

local DB
local C = {}
AddelineComunicar = C
local ui = {}

local function Print(m) DEFAULT_CHAT_FRAME:AddMessage("|cffcc66ffAddeline Mensajes|r: " .. m) end

-- canales (match = nombre del canal numerado; "other" usa el que escribas)
local CHANS = {
    { key = "lafonda",  label = "La Fonda",    kind = "CHANNEL", match = "LaFonda" },
    { key = "general",  label = "General",     kind = "CHANNEL", match = "General" },
    { key = "comercio", label = "Comercio",    kind = "CHANNEL", match = "Comercio" },
    { key = "guild",    label = "Hermandad",   kind = "GUILD" },
    { key = "party",    label = "Grupo",       kind = "PARTY" },
    { key = "raid",     label = "Banda",       kind = "RAID" },
    { key = "bg",       label = "Campo de batalla", kind = "INSTANCE_CHAT" },
    { key = "yell",     label = "Gritar",      kind = "YELL" },
    { key = "say",      label = "Decir",       kind = "SAY" },
    { key = "other",    label = "Otro canal:", kind = "CHANNEL" },
}
local CHAN_BY_KEY = {}
for _, c in ipairs(CHANS) do CHAN_BY_KEY[c.key] = c end

------------------------------------------------------------------------
-- Utilidades
------------------------------------------------------------------------
local function Squash(s) return ((s or ""):lower():gsub("%s+", "")) end

-- numero del canal al que estas unido (La Fonda, General, ...)
local function FindChannel(name)
    if not name or name == "" then return end
    local id = GetChannelName(name)
    if id and id > 0 then return id end
    local want = Squash(name)
    local list = { GetChannelList() }
    for i = 1, #list - 1 do
        local cid, cname = list[i], list[i + 1]
        if type(cid) == "number" and type(cname) == "string" then
            local have = Squash(cname)
            if have == want or have:sub(1, #want) == want then return cid end
        end
    end
end

-- devuelve tipo de chat y numero de canal, o nil y el motivo
local function Target(key, other)
    local c = CHAN_BY_KEY[key]
    if not c then return nil, "?" end
    if c.kind == "CHANNEL" then
        local name = c.match or other or ""
        local id = FindChannel(name)
        if id then return "CHANNEL", id end
        return nil, "no estás en el canal " .. (name ~= "" and name or "?")
    elseif c.kind == "GUILD" then
        if IsInGuild() then return "GUILD" end
        return nil, "no tienes hermandad"
    elseif c.kind == "PARTY" then
        if IsInGroup(LE_PARTY_CATEGORY_HOME) then return "PARTY" end
        return nil, "no estás en grupo"
    elseif c.kind == "RAID" then
        if IsInRaid(LE_PARTY_CATEGORY_HOME) then return "RAID" end
        return nil, "no estás en banda"
    elseif c.kind == "INSTANCE_CHAT" then
        if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
        return nil, "no estás en un campo de batalla"
    end
    return c.kind
end

-- el chat no acepta saltos de linea ni el caracter "|"
local function Clean(t)
    t = (t or ""):gsub("[\r\n]+", " "):gsub("|", "/")
    t = strtrim(t)
    if #t > MAX_LEN then
        t = t:sub(1, MAX_LEN)
        t = t:gsub("[\192-\255][\128-\191]*$", "")   -- no cortar una letra con tilde a la mitad
    end
    return t
end

local function Preview(t, n)
    if #t <= n then return t end
    return t:sub(1, n):gsub("[\192-\255][\128-\191]*$", "") .. "..."
end

local function ChanNames(s)
    local out = {}
    for _, c in ipairs(CHANS) do
        if s.chans[c.key] then
            out[#out + 1] = (c.key == "other") and (s.other ~= "" and s.other or "?") or c.label
        end
    end
    return table.concat(out, ", ")
end

local function Clock(rem)
    if rem < 0 then rem = 0 end
    if rem >= 3600 then return ("%dh %02dm %02ds"):format(floor(rem / 3600), floor(rem % 3600 / 60), rem % 60) end
    if rem >= 60 then return ("%d min %02d s"):format(floor(rem / 60), rem % 60) end
    return rem .. " s"
end

-- "cada 30 s", "cada 5 min", "cada 1 min 30 s"
local function EveryText(secs)
    if secs < 60 then return secs .. " s" end
    if secs % 60 == 0 then return (secs / 60) .. " min" end
    return ("%d min %d s"):format(floor(secs / 60), secs % 60)
end

-- siguiente vez que el reloj marca HH:MM (hoy o manana)
local function NextAtClock(hhmm)
    local h, m, sec = (hhmm or ""):match("^(%d%d?):(%d%d):?(%d*)$")
    h, m, sec = tonumber(h), tonumber(m), tonumber(sec) or 0
    if not h or h > 23 or m > 59 or sec > 59 then return end
    local d = date("*t")
    d.hour, d.min, d.sec = h, m, sec
    local t = time(d)
    if t <= time() then t = t + 86400 end
    return t
end

------------------------------------------------------------------------
-- Envio (cola con espacio entre mensajes)
------------------------------------------------------------------------
local queue, nextAt = {}, 0

local function Enqueue(msg, chatType, id)
    local now = GetTime()
    if nextAt < now then nextAt = now end
    queue[#queue + 1] = { at = nextAt, msg = msg, t = chatType, id = id }
    nextAt = nextAt + GAP
end

-- mensajes que esperan un clic: { text, key, other }
local pending = {}

local function AddPending(text, key, other)
    for _, p in ipairs(pending) do
        if p.text == text and p.key == key and p.other == other then return end
    end
    pending[#pending + 1] = { text = text, key = key, other = other }
end

-- cuantos esperan, y el canal y texto del primero
function C.Pending()
    local p = pending[1]
    if not p then return 0 end
    return #pending, p.key == "other" and p.other or CHAN_BY_KEY[p.key].label, p.text
end

-- solo se llama desde un clic; manda uno por clic
function C.SendPending()
    local p = pending[1]
    if not p then return end
    if Addeline.ChatLocked() then Print("el juego bloquea el chat de los addons durante la BG; envíalo al terminar") return end
    table.remove(pending, 1)
    local t, id = Target(p.key, p.other)
    if t then Addeline.Send(p.text, t, id) else Print("|cffff6666no se envió:|r " .. id) end
end

-- click = true cuando viene de un clic: el primero que lo pida sale de una vez
local function SendMsg(s, click)
    local sent, fails, waiting = 0, {}, 0
    for _, c in ipairs(CHANS) do
        if s.chans[c.key] then
            local t, id = Target(c.key, s.other)
            if t and Addeline.NeedsClick(t) then
                if click then
                    click = false
                    Addeline.Send(s.text, t, id)
                    sent = sent + 1
                else
                    AddPending(s.text, c.key, s.other)
                    waiting = waiting + 1
                end
            elseif t then Enqueue(s.text, t, id); sent = sent + 1
            else fails[#fails + 1] = id end
        end
    end
    if #fails > 0 then Print("|cffff6666no se envió:|r " .. table.concat(fails, ", ")) end
    return sent, waiting
end

------------------------------------------------------------------------
-- Programador
------------------------------------------------------------------------
local tick = 0
local timer = CreateFrame("Frame")
timer:SetScript("OnUpdate", function(self, e)
    local q = queue[1]
    local locked = Addeline.ChatLocked()
    if q and GetTime() >= q.at and not locked then
        table.remove(queue, 1)
        Addeline.Send(q.msg, q.t, q.id)
    end
    tick = tick + e
    if tick < 1 or not DB then return end
    tick = 0
    local now = time()
    for _, s in ipairs(DB.schedules) do
        -- con el chat bloqueado (BG) el envio espera a que termine
        if s.active and now >= s.next and not locked then
            SendMsg(s)
            s.sent = s.sent + 1
            if s.times > 0 and s.sent >= s.times then
                s.active = false
                Print(("terminado (%d envíos): %s"):format(s.sent, Preview(s.text, 40)))
            else
                s.next = now + s.secs
            end
        end
    end
    if ui.f and ui.f:IsShown() then C.RefreshList() end
end)

------------------------------------------------------------------------
-- Ventana
------------------------------------------------------------------------
local function Text(parent, txt, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormalSmall")
    fs:SetText(txt)
    return fs
end

local function Input(name, w, anchor, dx)
    local e = CreateFrame("EditBox", name, ui.f, "InputBoxTemplate")
    e:SetSize(w, 20)
    e:SetAutoFocus(false)
    e:SetPoint("LEFT", anchor, "RIGHT", dx or 10, 0)
    e:SetScript("OnEscapePressed", e.ClearFocus)
    e:SetScript("OnEnterPressed", e.ClearFocus)
    return e
end

local function Button(label, w, onClick)
    local b = CreateFrame("Button", nil, ui.f, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetText(label)
    b:SetScript("OnClick", onClick)
    return b
end

local function ReadForm()
    local s = { chans = {} }
    s.text = Clean(ui.eb:GetText())
    for _, c in ipairs(CHANS) do
        if ui.checks[c.key]:GetChecked() then s.chans[c.key] = true end
    end
    s.other = strtrim(ui.other:GetText() or "")
    s.every = tonumber(ui.every:GetText()) or 0
    s.unit = ui.unit.value
    s.times = tonumber(ui.times:GetText()) or 0
    s.at = strtrim(ui.at:GetText() or "")
    return s
end

local function FillForm(s)
    ui.eb:SetText(s.text or "")
    for _, c in ipairs(CHANS) do ui.checks[c.key]:SetChecked(s.chans and s.chans[c.key] and true or false) end
    ui.other:SetText(s.other or "")
    ui.every:SetText(tostring(s.every or 5))
    ui.SetUnit(s.unit or "min")
    ui.times:SetText(tostring(s.times or 0))
    ui.at:SetText(s.at or "")
end

local function SaveDraft()
    if ui.f then DB.draft = ReadForm() end
end

-- revisa el formulario; nil si todo bien, o el error
local function Check(s, forSchedule)
    if s.text == "" then return "escribe un mensaje" end
    if not next(s.chans) then return "marca al menos un canal" end
    if s.chans.other and s.other == "" then return "escribe el nombre del otro canal" end
    if forSchedule then
        if s.every < 1 then return "repetir cada: escribe un número" end
        local secs = s.every * (s.unit == "seg" and 1 or 60)
        if secs < 5 then return "repetir cada: mínimo 5 segundos (antispam)" end
        local n = 0
        for _ in pairs(s.chans) do n = n + 1 end
        if secs < n * GAP + 1 then
            return ("con %d canales, repetir cada mínimo %d segundos"):format(n, ceil(n * GAP + 1))
        end
        if s.times < 0 then return "veces: 0 o más" end
        if s.at ~= "" and not NextAtClock(s.at) then return "hora inválida, usa HH:MM (ej. 21:30)" end
        if #DB.schedules >= MAX_SCHED then return ("máximo %d programados; borra uno"):format(MAX_SCHED) end
    end
end

local function SendNow()
    local s = ReadForm()
    local err = Check(s, false)
    if err then Print("|cffff6666" .. err .. "|r") return end
    if Addeline.ChatLocked() then Print("el juego bloquea el chat de los addons durante la BG; envíalo al terminar") return end
    local n, w = SendMsg(s, true)
    if n > 0 then Print(("enviado a %d canal%s"):format(n, n == 1 and "" or "es")) end
    if w > 0 then Print(("faltan %d: clic en la pastilla |cffffd100Enviar|r por cada uno (el juego pide un clic por canal)"):format(w)) end
end

local function Program()
    local s = ReadForm()
    local err = Check(s, true)
    if err then Print("|cffff6666" .. err .. "|r") return end
    s.every, s.times = floor(s.every), floor(s.times)
    s.secs = s.every * (s.unit == "seg" and 1 or 60)
    s.sent, s.active = 0, true
    s.next = (s.at ~= "") and NextAtClock(s.at) or time()
    DB.schedules[#DB.schedules + 1] = s
    Print(("programado: %s, cada %s%s%s"):format(ChanNames(s), EveryText(s.secs),
        s.times > 0 and (", " .. s.times .. " veces") or ", sin parar",
        s.at ~= "" and (", desde las " .. s.at) or ""))
    for _, c in ipairs(CHANS) do
        if s.chans[c.key] and Addeline.NeedsClick(c.kind) then
            Print("en La Fonda, General, Comercio, Gritar y Decir el juego pide un clic: a la hora saldrá la pastilla |cffffd100Enviar|r")
            break
        end
    end
    C.RefreshList()
end

local function Build()
    local f = CreateFrame("Frame", "AddelineComunicarFrame", UIParent, "BackdropTemplate")
    ui.f = f
    f:SetSize(400, 506)
    f:SetFrameStrata("DIALOG")
    f:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    f:SetBackdropColor(0.03, 0.02, 0.06, 0.92)
    f:SetBackdropBorderColor(0.55, 0.3, 0.8, 0.9)
    f:SetMovable(true); f:SetClampedToScreen(true); f:EnableMouse(true)
    if DB.point then
        f:SetPoint(DB.point[1], UIParent, DB.point[2], DB.point[3], DB.point[4])
    else
        f:SetPoint("CENTER")
    end
    tinsert(UISpecialFrames, "AddelineComunicarFrame")   -- Esc la cierra
    f:SetScript("OnHide", SaveDraft)

    -- barra de titulo
    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", 1, -1); header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(22)
    local hbg = header:CreateTexture(nil, "BACKGROUND")
    hbg:SetAllPoints(); hbg:SetColorTexture(0.35, 0.12, 0.5, 0.95)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() f:StartMoving() end)
    header:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local p, _, rp, x, y = f:GetPoint()
        DB.point = { p, rp, x, y }
    end)
    local title = header:CreateFontString(nil, "OVERLAY")
    title:SetFont(FONT, 11, "OUTLINE")
    title:SetPoint("LEFT", 6, 0)
    title:SetText("|cffcc66ffAddeline|r Mensajes programados")
    -- X para cerrar (va sobre la ventana, no sobre la barra: si no, solo
    -- escondia la barra de titulo)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetSize(28, 28)
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", 3, 3)
    close:SetFrameLevel(header:GetFrameLevel() + 5)
    close:SetScript("OnClick", function() f:Hide() end)
    close:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Cerrar\n|cffaaaaaaLos programados siguen enviándose aunque la cierres|r", 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    close:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- mensaje
    local lbl = Text(f, "Mensaje:")
    lbl:SetPoint("TOPLEFT", 12, -30)
    ui.count = Text(f, "0/" .. MAX_LEN, "GameFontHighlightSmall")
    ui.count:SetPoint("TOPRIGHT", -12, -30)

    local box = CreateFrame("Frame", nil, f, "BackdropTemplate")
    box:SetPoint("TOPLEFT", 10, -44); box:SetPoint("TOPRIGHT", -10, -44)
    box:SetHeight(74)
    box:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    box:SetBackdropColor(0, 0, 0, 0.6)
    box:SetBackdropBorderColor(0.4, 0.4, 0.4, 0.8)

    local sf = CreateFrame("ScrollFrame", "AddelineComunicarScroll", box, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 6, -6); sf:SetPoint("BOTTOMRIGHT", -26, 6)
    local eb = CreateFrame("EditBox", "AddelineComunicarText", sf)
    ui.eb = eb
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetFontObject(ChatFontNormal)
    eb:SetWidth(344); eb:SetHeight(62)
    eb:SetMaxBytes(MAX_LEN + 1)
    eb:SetScript("OnEscapePressed", eb.ClearFocus)
    eb:SetScript("OnTextChanged", function(self)
        local t = self:GetText()
        if t:find("[\r\n]") then self:SetText((t:gsub("[\r\n]+", " "))) return end
        local n = #t
        ui.count:SetText((n >= MAX_LEN - 20 and "|cffff6666" or "") .. n .. "/" .. MAX_LEN)
        if ScrollingEdit_OnTextChanged then ScrollingEdit_OnTextChanged(self, sf) end
    end)
    if ScrollingEdit_OnCursorChanged and ScrollingEdit_OnUpdate then
        eb:SetScript("OnCursorChanged", ScrollingEdit_OnCursorChanged)
        eb:SetScript("OnUpdate", function(self, e) ScrollingEdit_OnUpdate(self, e, sf) end)
    end
    sf:SetScrollChild(eb)
    box:EnableMouse(true)
    box:SetScript("OnMouseDown", function() eb:SetFocus() end)

    -- canales
    local lblC = Text(f, "Enviar a (uno o varios):")
    lblC:SetPoint("TOPLEFT", 12, -126)
    ui.checks = {}
    for i, c in ipairs(CHANS) do
        local cb = CreateFrame("CheckButton", "AddelineComunicarCheck" .. i, f, "UICheckButtonTemplate")
        cb:SetSize(22, 22)
        if c.key == "other" then
            cb:SetPoint("TOPLEFT", 12, -208)
        else
            local col, row = (i - 1) % 3, floor((i - 1) / 3)
            cb:SetPoint("TOPLEFT", 12 + col * 128, -140 - row * 22)
        end
        local fs = cb.Text or cb.text or _G["AddelineComunicarCheck" .. i .. "Text"]
        if fs then fs:SetFontObject(GameFontHighlightSmall); fs:SetText(c.label) end
        ui.checks[c.key] = cb
    end
    ui.other = Input("AddelineComunicarOther", 130, ui.checks.other, 70)
    local otherHint = Text(f, "(nombre del canal)", "GameFontDisableSmall")
    otherHint:SetPoint("LEFT", ui.other, "RIGHT", 6, 0)

    -- programacion
    local lblE = Text(f, "Repetir cada")
    lblE:SetPoint("TOPLEFT", 14, -246)
    ui.every = Input("AddelineComunicarEvery", 34, lblE, 10)
    ui.every:SetNumeric(true); ui.every:SetMaxLetters(4)
    -- boton que cambia entre minutos y segundos
    local unit = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    unit:SetSize(46, 20)
    unit:SetPoint("LEFT", ui.every, "RIGHT", 4, 0)
    ui.unit = unit
    function ui.SetUnit(v)
        unit.value = (v == "seg") and "seg" or "min"
        unit:SetText(unit.value)
    end
    unit:SetScript("OnClick", function() ui.SetUnit(unit.value == "min" and "seg" or "min") end)
    unit:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Clic: cambiar entre minutos y segundos", 1, 1, 1)
        GameTooltip:Show()
    end)
    unit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ui.SetUnit("min")
    local lblM = Text(f, "Veces")
    lblM:SetPoint("LEFT", unit, "RIGHT", 8, 0)
    ui.times = Input("AddelineComunicarTimes", 34, lblM, 10)
    ui.times:SetNumeric(true); ui.times:SetMaxLetters(4)
    local hintT = Text(f, "(0 = sin parar)", "GameFontDisableSmall")
    hintT:SetPoint("LEFT", ui.times, "RIGHT", 4, 0)

    local lblA = Text(f, "Empezar a las")
    lblA:SetPoint("TOPLEFT", 14, -272)
    ui.at = Input("AddelineComunicarAt", 50, lblA, 10)
    ui.at:SetMaxLetters(8)
    local hintA = Text(f, "(HH:MM o HH:MM:SS, vacío = ya)", "GameFontDisableSmall")
    hintA:SetPoint("LEFT", ui.at, "RIGHT", 4, 0)

    -- botones
    local bNow = Button("Enviar ahora", 98, SendNow)
    bNow:SetPoint("TOPLEFT", 12, -300)
    local bProg = Button("Programar", 90, Program)
    bProg:SetPoint("LEFT", bNow, "RIGHT", 6, 0)
    local bClear = Button("Limpiar", 80, function()
        FillForm({ text = "", chans = {}, other = "", every = 5, times = 0, at = "" })
    end)
    bClear:SetPoint("LEFT", bProg, "RIGHT", 6, 0)
    local bClose = Button("Cerrar", 80, function() f:Hide() end)
    bClose:SetPoint("LEFT", bClear, "RIGHT", 6, 0)

    -- proximo envio, en grande y con segundos
    ui.nextFS = f:CreateFontString(nil, "OVERLAY")
    ui.nextFS:SetFont(FONT, 12, "OUTLINE")
    ui.nextFS:SetPoint("TOPLEFT", 12, -330)
    ui.nextFS:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    ui.nextFS:SetJustifyH("LEFT")

    -- lista de programados
    local lblL = Text(f, "Programados  |cff999999(clic en uno para cargarlo arriba)|r")
    lblL:SetPoint("TOPLEFT", 12, -352)
    ui.rows = {}
    for i = 1, MAX_SCHED do
        local r = CreateFrame("Button", nil, f)
        r:SetSize(376, 22)
        r:SetPoint("TOPLEFT", 12, -368 - (i - 1) * 22)
        r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        r.txt = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.txt:SetPoint("LEFT", 2, 0)
        r.txt:SetPoint("RIGHT", -80, 0)
        r.txt:SetHeight(20)
        r.txt:SetJustifyH("LEFT")
        if r.txt.SetWordWrap then r.txt:SetWordWrap(false) end
        r.del = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
        r.del:SetSize(22, 20); r.del:SetPoint("RIGHT", 0, 0); r.del:SetText("X")
        r.pause = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
        r.pause:SetSize(54, 20); r.pause:SetPoint("RIGHT", r.del, "LEFT", -2, 0)
        r.del:SetScript("OnClick", function()
            table.remove(DB.schedules, r.index); C.RefreshList()
        end)
        r.pause:SetScript("OnClick", function()
            local s = DB.schedules[r.index]
            if not s then return end
            s.active = not s.active
            if s.active then
                if s.times > 0 and s.sent >= s.times then s.sent = 0 end
                if s.next < time() then s.next = time() end
            end
            C.RefreshList()
        end)
        r:SetScript("OnClick", function()
            local s = DB.schedules[r.index]
            if s then FillForm(s) end
        end)
        r:SetScript("OnEnter", function(self)
            local s = DB.schedules[self.index]
            if not s then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(ChanNames(s), 0.8, 0.5, 1)
            GameTooltip:AddLine(s.text, 1, 1, 1, true)
            GameTooltip:AddLine(("cada %s, %s"):format(EveryText(s.secs),
                s.times > 0 and (s.sent .. " de " .. s.times .. " envíos") or (s.sent .. " envíos, sin parar")), 0.7, 0.7, 0.7)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        ui.rows[i] = r
    end
    ui.empty = Text(f, "(ninguno todavía)", "GameFontDisableSmall")
    ui.empty:SetPoint("TOPLEFT", 16, -372)

    local credit = f:CreateFontString(nil, "OVERLAY")
    credit:SetFont(FONT, 8)
    credit:SetPoint("BOTTOMRIGHT", -6, 4)
    credit:SetText("|cff999999by Addeline|r")

    FillForm(DB.draft or { chans = {} })
    f:Hide()   -- nace visible; Toggle es quien la muestra
end

function C.RefreshList()
    if not ui.f then return end
    local now = time()
    for i, r in ipairs(ui.rows) do
        local s = DB.schedules[i]
        r.index = i
        if s then
            local state
            if s.active then
                state = "|cff33ff33en " .. Clock(s.next - now) .. "|r"
            elseif s.times > 0 and s.sent >= s.times then
                state = "|cff999999terminado|r"
            else
                state = "|cffffd100pausado|r"
            end
            local count = s.times > 0 and (s.sent .. "/" .. s.times) or (s.sent .. " env.")
            r.txt:SetText(("%s  |cff999999%s · cada %s|r  |cffcc99ff%s:|r %s"):format(state, count, EveryText(s.secs),
                ChanNames(s), Preview(s.text, 40)))
            r.pause:SetText(s.active and "Pausa" or "Seguir")
            r:Show()
        else
            r:Hide()
        end
    end
    if #DB.schedules == 0 then ui.empty:Show() else ui.empty:Hide() end

    -- el que sale primero
    local best
    for _, s in ipairs(DB.schedules) do
        if s.active and (not best or s.next < best.next) then best = s end
    end
    if best then
        ui.nextFS:SetText(("Próximo envío en |cff33ff33%s|r  |cff999999(%s)|r"):format(Clock(best.next - now), ChanNames(best)))
    elseif #DB.schedules > 0 then
        ui.nextFS:SetText("|cffffd100Todos los programados están en pausa|r")
    else
        ui.nextFS:SetText("|cff999999Nada programado|r")
    end
end

-- el programado que sale primero: segundos que faltan, canales, texto, intervalo
function C.Next()
    if not DB then return end
    local best
    for _, s in ipairs(DB.schedules) do
        if s.active and (not best or s.next < best.next) then best = s end
    end
    if best then return math.max(0, best.next - time()), ChanNames(best), best.text, EveryText(best.secs) end
end

-- boton suelto "Enviar", para cuando la ventana del medidor esta cerrada
local popup
function C.ShowPopup(show)
    if not popup then
        if not show then return end
        popup = CreateFrame("Button", "AddelineComunicarPopup", UIParent, "UIPanelButtonTemplate")
        popup:SetSize(240, 24)
        popup:SetPoint("TOP", 0, -150)
        popup:SetFrameStrata("HIGH")
        popup:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        popup:SetScript("OnClick", function(_, btn)
            if btn == "RightButton" then table.remove(pending, 1) else C.SendPending() end
        end)
        popup:SetScript("OnEnter", function(self)
            local _, _, text = C.Pending()
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(text or "", 1, 1, 1, true)
            GameTooltip:AddLine("Clic: enviar  ·  Clic derecho: descartar", 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        popup:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    local n, chan = C.Pending()
    if show and n > 0 then popup:SetText(("Enviar a %s (%d)"):format(chan, n)) end
    popup:SetShown(show and n > 0)
end

function C.Toggle()
    if not DB then return end
    if not ui.f then Build() end
    if ui.f:IsShown() then ui.f:Hide() else ui.f:Show(); C.RefreshList() end
end

------------------------------------------------------------------------
-- Carga y comandos: /mensajes
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(self, event, name)
    if name ~= "Addeline_Recount" then return end
    self:UnregisterEvent("ADDON_LOADED")
    AddelineComunicarDB = AddelineComunicarDB or {}
    DB = AddelineComunicarDB
    DB.schedules = DB.schedules or {}
    -- al entrar no se dispara todo de golpe: el primero sale a los 20 s
    local soon, n = time() + 20, 0
    for _, s in ipairs(DB.schedules) do
        s.sent = s.sent or 0
        s.secs = s.secs or (s.every or 5) * 60
        if s.active then
            n = n + 1
            if s.next < soon then s.next = soon end
        end
    end
    if n > 0 then
        Print(("tienes %d mensaje%s programado%s activo%s (|cffffd100/mensajes|r para verlos o pausarlos)")
            :format(n, n == 1 and "" or "s", n == 1 and "" or "s", n == 1 and "" or "s"))
    end
end)

SLASH_ADDELINEMENSAJES1 = "/mensajes"
SLASH_ADDELINEMENSAJES2 = "/programar"
SlashCmdList.ADDELINEMENSAJES = function(msg)
    local cmd = strlower(strtrim(msg or ""))
    if not DB then return end
    if cmd == "parar" or cmd == "pausa" then
        for _, s in ipairs(DB.schedules) do s.active = false end
        wipe(queue)
        wipe(pending)
        Print("todos los mensajes programados en pausa")
        C.RefreshList()
    else
        C.Toggle()
    end
end
