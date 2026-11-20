Addeline.RegisterModule("Addeline_Revive", "revive", "Addeline Revive", "Cuenta regresiva para la proxima resurreccion del cementerio en BG.", "/brt", function()
--[[
  Addeline Revive  -  by Camilo Andres Serrano Sanchez (Addeline)  (cliente 4.3.4 / Interface 40300)

  En los campos de batalla todos los cementerios resucitan en "olas" con un
  ciclo fijo (por defecto 30 s en servidores TrinityCore; configurable).
  Este addon aprende la FASE de ese ciclo y te muestra, mientras estas muerto
  sobre tu cadaver, cuantos segundos faltan para la proxima ola, para que
  liberes el espiritu justo antes (p.ej. a 2-3 s).

  Fuentes de sincronizacion (de mas a menos precisa):
    1. GetAreaSpiritHealerTime()  -> cuando eres fantasma cerca del Guia Espiritual
    2. Registro de combate: hechizo "Sanacion espiritual" (22012) / visual de
       resurreccion (24171) que ves al resucitar otros jugadores cerca.
    3. Tu propia resurreccion en el cementerio (PLAYER_UNGHOST).
]]

local ADDON_NAME = "Addeline"

local SPELL_SPIRIT_HEAL      = 22012
local SPELL_RES_VISUAL       = 24171
local DEFAULT_PERIOD         = 30

local defaults = {
    period      = nil,    -- ciclo manual (nil = automatico)
    learned     = nil,    -- ciclo aprendido del sanador
    alertAt     = 5,      -- aviso sonoro a X s
    winHigh     = 4,      -- ventana ideal para liberar: entre winHigh ...
    winLow      = 1.5,    -- ... y winLow segundos
    autoRelease = false,
    autoAt      = 2.5,
    sound       = true,
    showAlive   = false,  -- (antiguo, sin uso)
    mini        = true,   -- recuadro pequenito estando vivo en BG
    miniPoint   = nil,
    locked      = false,
    debug       = false,
    point       = nil,
    session     = nil,    -- fase guardada para sobrevivir a /reload
}

local DB
local state = {
    ref        = nil,   -- instante (GetTime) de una ola conocida
    refSrc     = nil,
    refAt      = nil,   -- cuando se obtuvo
    fine       = nil,   -- ciclo refinado medido en esta BG
    lastStrong = 0,
    lastHealer = nil,
    zone       = nil,
    inPvP      = false,
    resOffered = false,
    released   = false,
    alertWave  = nil,
    test       = false,
    seenSpells = {},
}

------------------------------------------------------------------------
-- Utilidades
------------------------------------------------------------------------
local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffcc66ffAddeline Revive|r: " .. tostring(msg))
end

local function Debug(msg)
    if DB and DB.debug then Print("|cff999999" .. tostring(msg) .. "|r") end
end

local function BasePeriod()
    return DB.period or DB.learned or DEFAULT_PERIOD
end

local function Period()
    if DB.period then return DB.period end
    return state.fine or BasePeriod()
end

local function SaveSession()
    if state.ref then
        DB.session = { ref = state.ref, refAt = state.refAt, refSrc = state.refSrc,
                       fine = state.fine, zone = state.zone }
    else
        DB.session = nil
    end
end

local function ClearPhase()
    state.ref, state.refSrc, state.refAt, state.fine = nil, nil, nil, nil
    state.lastStrong, state.lastHealer = 0, nil
    DB.session = nil
end

-- Registra el instante de una ola (waveTime en escala GetTime()).
local function SetAnchor(waveTime, src, strong)
    local now = GetTime()
    if strong then
        if now - state.lastStrong < 3 then return end -- misma ola, varios eventos
        state.lastStrong = now
    end
    -- Refinar el ciclo real con dos anclas separadas por varias olas
    if state.ref and not DB.period then
        local P = BasePeriod()
        local delta = waveTime - state.ref
        local n = math.floor(delta / P + 0.5)
        if n >= 1 and n <= 40 then
            local measured = delta / n
            if math.abs(measured - P) < 0.6 then
                state.fine = measured
            end
        end
    end
    state.ref, state.refSrc, state.refAt = waveTime, src, now
    SaveSession()
    Debug(("ancla: %s (proxima ola en %.1f s, ciclo %.2f)"):format(src, (waveTime - now) % Period(), Period()))
end

-- Segundos hasta la proxima ola, o nil si no se conoce la fase.
local function Remaining()
    if not state.ref then return nil end
    local P = Period()
    local rem = (state.ref - GetTime()) % P
    return rem
end

------------------------------------------------------------------------
-- Interfaz
------------------------------------------------------------------------
local f = CreateFrame("Frame", "AddelineReviveFrame", UIParent)
f:SetSize(210, 92)
f:SetPoint("TOP", UIParent, "TOP", 0, -140)
f:SetFrameStrata("HIGH")
f:SetBackdrop({
    bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
f:SetBackdropColor(0, 0, 0, 0.75)
f:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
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

local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
title:SetPoint("TOP", 0, -7)
title:SetText("Próxima resurrección")

local big = f:CreateFontString(nil, "OVERLAY")
big:SetFont("Fonts\\FRIZQT__.TTF", 30, "OUTLINE")
big:SetPoint("TOP", 0, -21)

local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
sub:SetPoint("TOP", big, "BOTTOM", 0, -3)

local info = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
info:SetPoint("BOTTOM", 0, 6)

local credit = f:CreateFontString(nil, "OVERLAY")
credit:SetFont("Fonts\\FRIZQT__.TTF", 9)
credit:SetPoint("TOP", f, "BOTTOM", 0, -2)
credit:SetJustifyH("CENTER")
credit:SetText("|cffcc66ffAddeline Revive|r |cff999999by Addeline - Shaman Draenei Alianza|r\n|cff999999WhatsApp +57 320 941 5494|r")

-- Posicion por defecto: a la derecha del cartel "Resurreccion en X segundos"
-- de Blizzard (arriba a la derecha), para no quedar tapado por el.
-- Se calcula en proporcion a la pantalla, asi sirve en cualquier resolucion.
local function SetDefaultPoint()
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    f:ClearAllPoints()
    f:SetPoint("TOP", UIParent, "TOP", math.floor(w * 0.294 + 0.5), -math.floor(h * 0.207 + 0.5))
end

------------------------------------------------------------------------
-- Recuadro pequenito (estando vivo en BG)
------------------------------------------------------------------------
local mini = CreateFrame("Frame", "AddelineReviveMini", UIParent)
mini:SetSize(76, 20)
mini:SetFrameStrata("MEDIUM")
mini:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 },
})
mini:SetBackdropColor(0.04, 0.02, 0.08, 0.8)
mini:SetBackdropBorderColor(0.7, 0.4, 1, 0.9)
mini:SetMovable(true)
mini:SetClampedToScreen(true)
mini:RegisterForDrag("LeftButton")
mini:SetScript("OnDragStart", function(self) if not DB.locked then self:StartMoving() end end)
mini:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    DB.miniPoint = { p, rp, x, y }
end)
mini:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Próxima ola de resurrección", 1, 1, 1)
    GameTooltip:AddLine("Al morir se abre el contador grande.", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("/brt mini para ocultarlo", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end)
mini:SetScript("OnLeave", function() GameTooltip:Hide() end)
mini:Hide()

local miniText = mini:CreateFontString(nil, "OVERLAY")
miniText:SetFont("Fonts\\FRIZQT__.TTF", 11, "OUTLINE")
miniText:SetPoint("CENTER", 0, 1)

local miniBar = CreateFrame("StatusBar", nil, mini)
miniBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
miniBar:SetPoint("BOTTOMLEFT", 2, 2)
miniBar:SetPoint("BOTTOMRIGHT", -2, 2)
miniBar:SetHeight(2)
miniBar:SetMinMaxValues(0, 1)

local function SetMiniDefaultPoint()
    mini:ClearAllPoints()
    mini:SetPoint("TOP", f, "TOP", 0, 0)
end

local function ApplySettings()
    f:EnableMouse(not DB.locked)
    mini:EnableMouse(true)
    if DB.miniPoint then
        mini:ClearAllPoints()
        mini:SetPoint(DB.miniPoint[1], UIParent, DB.miniPoint[2], DB.miniPoint[3], DB.miniPoint[4])
    else
        SetMiniDefaultPoint()
    end
    if DB.point then
        f:ClearAllPoints()
        f:SetPoint(DB.point[1], UIParent, DB.point[2], DB.point[3], DB.point[4])
    else
        SetDefaultPoint()
    end
end

local function PlayAlert()
    if DB.sound then PlaySound("RaidWarning") end
end

------------------------------------------------------------------------
-- Logica por frame
------------------------------------------------------------------------
local function PollHealer()
    if not UnitIsGhost("player") then return end
    local t = GetAreaSpiritHealerTime and GetAreaSpiritHealerTime() or 0
    if not t or t <= 0.3 then state.lastHealer = nil; return end
    local now = GetTime()
    local prev = state.lastHealer
    state.lastHealer = t
    -- Aprender el ciclo: justo despues de una ola el valor salta hacia arriba
    if (prev and t > prev + 5) or (t > BasePeriod() + 0.5) then
        local learned = math.floor(t + 0.5)
        if learned >= 10 and learned <= 60 and learned ~= DB.learned then
            DB.learned = learned
            state.fine = nil
            Print(("ciclo de resurrección aprendido: %d s"):format(learned))
        end
    end
    -- Re-anclar como maximo cada 5 s (el valor del cliente ya es preciso)
    if not state.refAt or now - state.refAt > 5 or state.refSrc ~= "sanador" then
        SetAnchor(now + t, "sanador", false)
    end
end

local function ShouldShow()
    if state.test then return true end
    if not state.inPvP then return false end
    return UnitIsDeadOrGhost("player")
end

local function ShouldShowMini()
    if state.test then return true end
    return DB.mini and state.inPvP and not UnitIsDeadOrGhost("player")
end

local miniElapsed = 0
mini:SetScript("OnUpdate", function(self, e)
    miniElapsed = miniElapsed + e
    if miniElapsed < 0.1 then return end
    miniElapsed = 0
    if not ShouldShowMini() then self:Hide(); return end
    local rem, P = Remaining(), Period()
    if not rem then
        miniText:SetText("|cffcc66ffRez|r |cff999999?|r")
        miniBar:SetValue(0)
        return
    end
    local c = (rem <= 5) and "|cffffd100" or "|cffffffff"
    miniText:SetText(("|cffcc66ffRez|r %s%d s|r"):format(c, math.ceil(rem)))
    miniBar:SetValue(rem / P)
    if rem <= 5 then miniBar:SetStatusBarColor(1, 0.8, 0.1) else miniBar:SetStatusBarColor(0.7, 0.4, 1) end
end)

local elapsed = 0
f:SetScript("OnUpdate", function(self, e)
    elapsed = elapsed + e
    if elapsed < 0.05 then return end
    elapsed = 0

    if not ShouldShow() then self:Hide(); return end
    PollHealer()

    local rem = Remaining()
    local P = Period()
    local isDead  = UnitIsDead("player") and not UnitIsGhost("player")
    local isGhost = UnitIsGhost("player")
    if state.test then isDead, isGhost = true, false end

    if not rem then
        big:SetText("??")
        big:SetTextColor(0.7, 0.7, 0.7)
        sub:SetText("Ciclo desconocido: libera para sincronizar")
        info:SetText(("ciclo %d s"):format(P))
        return
    end

    big:SetText(("%.1f"):format(rem))

    local age = GetTime() - (state.refAt or GetTime())
    info:SetText(("ciclo %.1f s · %s · hace %ds"):format(P, state.refSrc or "?", age))

    if isGhost then
        big:SetTextColor(0.6, 0.8, 1)
        sub:SetText("Fantasma: resucitas en la próxima ola")
    elseif isDead then
        if rem <= DB.winHigh and rem >= DB.winLow then
            big:SetTextColor(0.2, 1, 0.2)
            sub:SetText("|cff33ff33¡LIBERA AHORA!|r")
        elseif rem < DB.winLow then
            big:SetTextColor(1, 0.25, 0.25)
            sub:SetText(("Muy justo, espera la siguiente (%.0f s)"):format(rem + P))
        elseif rem <= DB.winHigh + 5 then
            big:SetTextColor(1, 0.85, 0.1)
            sub:SetText("Prepárate...")
        else
            big:SetTextColor(1, 1, 1)
            sub:SetText("Tienes tiempo: revisa la pelea")
        end

        -- Aviso sonoro, una vez por ola
        local waveId = math.floor((GetTime() + rem) * 10)
        if rem <= DB.alertAt and rem > DB.winLow and state.alertWave ~= waveId then
            state.alertWave = waveId
            PlayAlert()
        end

        -- Liberacion automatica opcional
        if DB.autoRelease and not state.test and not state.released and not state.resOffered
           and rem <= DB.autoAt and rem > 0.5
           and not (HasSoulstone and HasSoulstone()) then
            state.released = true
            Print(("liberando automáticamente (%.1f s para la ola)"):format(rem))
            RepopMe()
        end
    else
        big:SetTextColor(0.8, 0.8, 0.8)
        sub:SetText("Vivo")
    end
end)

------------------------------------------------------------------------
-- Eventos
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("ZONE_CHANGED_NEW_AREA")
ev:RegisterEvent("PLAYER_DEAD")
ev:RegisterEvent("PLAYER_ALIVE")
ev:RegisterEvent("PLAYER_UNGHOST")
ev:RegisterEvent("RESURRECT_REQUEST")
ev:RegisterEvent("AREA_SPIRIT_HEALER_IN_RANGE")
ev:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")

local function UpdateZone()
    local _, itype = IsInInstance()
    local zone = GetRealZoneText()
    local wasPvP = state.inPvP
    state.inPvP = (itype == "pvp")
    if not state.inPvP then
        if wasPvP or state.ref then ClearPhase() end
        state.zone = nil
        return
    end
    if state.zone and state.zone ~= zone then ClearPhase() end
    if not wasPvP then
        -- recien entramos: descartar cualquier fase en memoria (p.ej. modo prueba)
        state.ref, state.refSrc, state.refAt, state.fine = nil, nil, nil, nil
    end
    state.zone = zone
    -- Restaurar la fase tras un /reload dentro de la misma BG
    if not state.ref and DB.session and DB.session.zone == zone
       and DB.session.ref and math.abs(GetTime() - DB.session.ref) < 1800 then
        state.ref, state.refAt, state.refSrc, state.fine =
            DB.session.ref, DB.session.refAt, DB.session.refSrc, DB.session.fine
        Debug("fase restaurada tras /reload")
    end
end

local function OnCombatLog(...)
    local _, sub_ev, _, _, srcName, _, _, _, dstName, _, _, spellId, spellName = ...
    if not state.inPvP then return end
    if (spellId == SPELL_SPIRIT_HEAL or spellId == SPELL_RES_VISUAL)
       and (sub_ev == "SPELL_CAST_SUCCESS" or sub_ev == "SPELL_AURA_APPLIED" or sub_ev == "SPELL_HEAL") then
        SetAnchor(GetTime(), "combate", true)
        return
    end
    if DB.debug and spellName then
        local n = spellName:lower()
        if n:find("spirit", 1, true) or n:find("esp\195\173ritu", 1, true)
           or n:find("resurrec", 1, true) then
            local key = sub_ev .. spellId
            if not state.seenSpells[key] then
                state.seenSpells[key] = true
                Debug(("CL %s %d '%s' %s -> %s"):format(sub_ev, spellId, spellName,
                    tostring(srcName), tostring(dstName)))
            end
        end
    end
end

ev:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON_NAME then return end
        AddelineReviveDB = AddelineReviveDB or {}
        DB = AddelineReviveDB
        for k, v in pairs(defaults) do if DB[k] == nil then DB[k] = v end end
        ApplySettings()
        self:UnregisterEvent("ADDON_LOADED")
        return
    end
    if not DB then return end

    if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        UpdateZone()
    elseif event == "PLAYER_DEAD" then
        state.released, state.resOffered, state.alertWave = false, false, nil
    elseif event == "PLAYER_ALIVE" then
        state.resOffered = false
    elseif event == "PLAYER_UNGHOST" then
        -- En BG, salir de fantasma = resucitado por la ola (~0.5 s despues)
        if state.inPvP then SetAnchor(GetTime() - 0.5, "tu resurrección", true) end
        state.resOffered = false
    elseif event == "RESURRECT_REQUEST" then
        state.resOffered = true
    elseif event == "AREA_SPIRIT_HEALER_IN_RANGE" then
        PollHealer()
    elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
        OnCombatLog(...)
    end

    if ShouldShow() then f:Show() end
    if ShouldShowMini() then mini:Show() end
end)

------------------------------------------------------------------------
-- Comandos:  /addeline  o  /brt
------------------------------------------------------------------------
local function OnOff(v) return v and "|cff33ff33on|r" or "|cffff3333off|r" end

SLASH_BGREZTIMER1 = "/brt"
SLASH_BGREZTIMER2 = "/bgrez"
SlashCmdList.BGREZTIMER = function(msg)
    local cmd, a, b = strsplit(" ", (msg or ""):lower())
    if cmd == "test" then
        state.test = not state.test
        if state.test and not state.ref then SetAnchor(GetTime() + 12, "prueba", false) end
        if state.test then f:Show(); mini:Show()
        elseif not state.inPvP then ClearPhase() end
        Print("modo prueba " .. OnOff(state.test) .. " (arrastra la ventana para moverla)")
    elseif cmd == "lock" then
        DB.locked = not DB.locked; ApplySettings()
        Print("ventana bloqueada " .. OnOff(DB.locked))
    elseif cmd == "periodo" or cmd == "ciclo" then
        if a == "auto" then DB.period = nil; DB.learned = nil
        else local n = tonumber(a); if n and n >= 5 and n <= 120 then DB.period = n end end
        state.fine = nil
        Print(("ciclo: %s s (%s)"):format(Period(), DB.period and "manual" or "automático"))
    elseif cmd == "alerta" then
        local n = tonumber(a); if n then DB.alertAt = n end
        Print(("aviso sonoro a %.1f s"):format(DB.alertAt))
    elseif cmd == "ventana" then
        local h, l = tonumber(a), tonumber(b)
        if h and l and h > l then DB.winHigh, DB.winLow = h, l end
        Print(("ventana ideal para liberar: entre %.1f y %.1f s"):format(DB.winHigh, DB.winLow))
    elseif cmd == "auto" then
        if a == "on" then DB.autoRelease = true elseif a == "off" then DB.autoRelease = false end
        local n = tonumber(b) or tonumber(a); if n then DB.autoAt = n end
        Print(("liberación automática %s a %.1f s"):format(OnOff(DB.autoRelease), DB.autoAt))
    elseif cmd == "sonido" then
        DB.sound = not DB.sound; Print("sonido " .. OnOff(DB.sound))
    elseif cmd == "vivo" or cmd == "mini" then
        DB.mini = not DB.mini; Print("recuadro pequeño estando vivo en BG " .. OnOff(DB.mini))
        if ShouldShowMini() then mini:Show() end
    elseif cmd == "debug" then
        DB.debug = not DB.debug; Print("debug " .. OnOff(DB.debug))
    elseif cmd == "reset" then
        DB.point = nil; SetDefaultPoint()
        DB.miniPoint = nil; SetMiniDefaultPoint()
        Print("posición restablecida")
    elseif cmd == "estado" then
        local rem = Remaining()
        Print(("BG: %s | ciclo %.2f s | fase: %s | próxima ola: %s"):format(
            tostring(state.inPvP), Period(), state.refSrc or "desconocida",
            rem and ("%.1f s"):format(rem) or "?"))
    else
        Print("comandos (/brt o /bgrez):")
        Print("  test - mostrar/ocultar ventana de prueba (para moverla)")
        Print("  lock - bloquear/desbloquear la ventana")
        Print("  periodo <seg>|auto - fijar el ciclo (ej. 25) o volver a automático")
        Print("  alerta <seg> - segundo del aviso sonoro (actual " .. DB.alertAt .. ")")
        Print("  ventana <alto> <bajo> - ventana verde para liberar (actual " .. DB.winHigh .. "-" .. DB.winLow .. ")")
        Print("  auto on|off [seg] - liberar automáticamente (" .. (DB.autoRelease and "on" or "off") .. ")")
        Print("  mini - recuadro pequeño estando vivo en BG (" .. (DB.mini and "on" or "off") .. ")")
        Print("  sonido | estado | debug | reset")
    end
end

-- el addon ya cargo: inicializar ahora la configuracion del modulo
ev:GetScript("OnEvent")(ev, "ADDON_LOADED", ADDON_NAME)
end)
