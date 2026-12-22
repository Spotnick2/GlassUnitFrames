-- GlassUnitFrames options panel (#39): Game Menu > Options > AddOns > Glass
-- Unit Frames. A canvas panel registered with Retail's Settings framework
-- (Settings.RegisterCanvasLayoutCategory + RegisterAddOnCategory, as Priestly
-- does on Forever). Check and radio buttons use UICheckButtonTemplate /
-- UIRadioButtonTemplate (both exist here, per the porting guide and Priestly),
-- with our own art only if one ever goes missing. The slider is hand-built on
-- purpose, for a compact label + value line (OptionsSliderTemplate exists too).
-- No UIDropDownMenu (a Retail-migration trap): choices are radio groups.
--
-- Everything the panel changes goes through GlassUF.Settings, the same
-- apply-and-save helpers as /guf, and
-- the panel re-reads the current state every time it opens, so a change made
-- with a slash command never leaves it showing stale values.
--
-- Sub-page "Cast bars" (#74): detach, scale and centre each cast bar, and the
-- player bar's latency / pushback switches. Registered right after the main
-- page (in order), hidden at creation (porting guide: a page created shown is
-- blank on its first visit).

GlassUF = GlassUF or {}
local Options = {}
GlassUF.Options = Options

local Glass, Frames, Blizzard = GlassUF.Glass, GlassUF.Frames, GlassUF.Blizzard

local panel = CreateFrame("Frame", "GlassUnitFramesOptions")
panel.name = "Glass Unit Frames"
-- Created shown, Settings' first display fires no OnShow, nothing is built,
-- and the page is blank until a later visit (porting guide; the owner saw it
-- until a sub-page was opened, #104). Hidden, the first display builds it.
panel:Hide()
local controls = {}      -- refresh() callbacks, run on every OnShow
local refreshing = false -- set while syncing controls, so a SetValue doesn't save
local category

local function db() return GlassUnitFramesDB end

-- Everything sits in a scroll child: the panel is due to outgrow the Settings
-- canvas, and UIPanelScrollFrameTemplate exists on this client (porting guide).
-- Without the template, a plain ScrollFrame still clips and scrolls by wheel.
local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -4)
scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -26, 4)
local content = CreateFrame("Frame", nil, scroll)
content:SetSize(660, 600)
scroll:SetScrollChild(content)
if not scroll.ScrollBar then
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local range = self:GetVerticalScrollRange()
        local v = math.max(0, math.min(range, self:GetVerticalScroll() - delta * 40))
        self:SetVerticalScroll(v)
    end)
end
-- The template shows its bar even with nothing to scroll: show it only when
-- the content is taller than the canvas.
if scroll.ScrollBar then
    scroll:HookScript("OnScrollRangeChanged", function(self, _, yrange)
        self.ScrollBar:SetShown((yrange or self:GetVerticalScrollRange()) > 0)
    end)
end
-- Keep the content as wide as the visible area.
scroll:SetScript("OnSizeChanged", function(self, w)
    if type(w) == "number" and w > 0 then content:SetWidth(w) end
end)

--------------------------------------------------------------------------------
-- Widgets
--------------------------------------------------------------------------------

local CHECK_ART = {
    normal    = "Interface\\Buttons\\UI-CheckBox-Up",
    pushed    = "Interface\\Buttons\\UI-CheckBox-Down",
    highlight = "Interface\\Buttons\\UI-CheckBox-Highlight",
    checked   = "Interface\\Buttons\\UI-CheckBox-Check",
}

-- CreateFrame with a template that may not exist on this client: a missing
-- template doesn't throw, it returns a bare frame, so `proof` names a field
-- the template would have created (Priestly, docs/FOREVER-PROBE.md).
local safeFrame = GlassUF.API.SafeFrame

local function label(parent, text, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    return fs
end

-- Two columns, each laid out top to bottom: the panel must fit the Settings
-- canvas without scrolling (one column overflowed it in game).
-- A column lays out top to bottom on `parent` (the main page's scroll child
-- by default, or a sub-page).
local function column(x, top, parent)
    return { x = x, y = top, parent = parent or content }
end

local function place(col, region, height, indent)
    region:SetPoint("TOPLEFT", col.parent, "TOPLEFT", col.x + (indent or 0), col.y)
    col.y = col.y - height
    return region
end

local function header(col, text)
    col.y = col.y - 6
    place(col, label(col.parent, text, "GameFontNormalLarge"), 26)
end

-- As tall as it wraps: a fixed one-line slot let a two-line note run into the
-- next one (the Combat zoom page, #96).
local function note(col, text, width)
    local fs = label(col.parent, text, "GameFontHighlightSmall")
    fs:SetWidth(width or 400)
    local h = fs:GetStringHeight()
    if type(h) ~= "number" or h ~= h or h <= 0 then h = 14 end
    place(col, fs, math.max(18, math.ceil(h) + 4), 4)
    return fs
end

local function button(parent, text, width, onClick)
    local b, templated = safeFrame("Button", parent, "UIPanelButtonTemplate", "Text")
    b:SetSize(width, 22)
    if not templated then
        local bg = b:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(b)
        bg:SetColorTexture(0.2, 0.2, 0.25, 0.9)
        b:SetNormalFontObject("GameFontHighlight")
    end
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

-- A labelled check button: UICheckButtonTemplate / UIRadioButtonTemplate when
-- the client has them (both ship here, per Priestly), else our own art.
local RADIO_ART = "Interface\\Buttons\\UI-RadioButton"   -- 4 cells: normal, checked, highlight, pushed
local function checkButton(text, radio, parent)
    parent = parent or content
    local cb, templated = safeFrame("CheckButton", parent, radio and "UIRadioButtonTemplate" or "UICheckButtonTemplate", "text")
    if not templated then
        if radio then
            cb:SetSize(16, 16)
            cb:SetNormalTexture(RADIO_ART)
            cb:GetNormalTexture():SetTexCoord(0, 0.25, 0, 1)
            cb:SetCheckedTexture(RADIO_ART)
            cb:GetCheckedTexture():SetTexCoord(0.25, 0.5, 0, 1)
            cb:SetHighlightTexture(RADIO_ART)
            cb:GetHighlightTexture():SetTexCoord(0.5, 0.75, 0, 1)
        else
            cb:SetSize(24, 24)
            cb:SetNormalTexture(CHECK_ART.normal)
            cb:SetPushedTexture(CHECK_ART.pushed)
            cb:SetHighlightTexture(CHECK_ART.highlight)
            cb:SetCheckedTexture(CHECK_ART.checked)
        end
    elseif not radio then
        cb:SetSize(24, 24)
    end
    local fs = label(parent, text)
    fs:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    cb.label = fs
    return cb
end

-- Mutually exclusive choices as radio buttons: { {value, text}, ... }.
local function radios(col, title, options, get, set)
    if title then place(col, label(col.parent, title), 22, 4) end
    local group = {}
    for _, o in ipairs(options) do
        local rb = checkButton(o[2], true, col.parent)
        rb.value = o[1]
        -- Re-sync the whole group either way: a refused choice snaps back.
        rb:SetScript("OnClick", function()
            set(o[1])
            controls.refreshAll()
        end)
        place(col, rb, 22, 8)
        group[#group + 1] = rb
    end
    controls[#controls + 1] = function()
        local current = get()
        for _, rb in ipairs(group) do rb:SetChecked(rb.value == current) end
    end
    return group
end

-- The same, laid out side by side on one line after a row label (compact
-- grids: one row per frame). `offsets[i]` is radio i's x after the label, so a
-- long option ("cur/max") gets the room it needs.
local function radioRow(col, rowLabel, options, get, set, labelWidth, offsets)
    local fs = label(col.parent, rowLabel)
    fs:SetWidth(labelWidth)
    place(col, fs, 0, 4)
    local group = { label = fs }
    for i, o in ipairs(options) do
        local rb = checkButton(o[2], true, col.parent)
        rb.value = o[1]
        rb:SetScript("OnClick", function()
            set(o[1])
            controls.refreshAll()
        end)
        rb:SetPoint("LEFT", fs, "LEFT", labelWidth + offsets[i], 0)
        group[#group + 1] = rb
    end
    col.y = col.y - 24
    controls[#controls + 1] = function()
        local current = get()
        for _, rb in ipairs(group) do rb:SetChecked(rb.value == current) end
    end
    return group
end

local function checkbox(col, text, get, set)
    local cb = checkButton(text, false, col.parent)
    place(col, cb, 28, 4)
    cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
    controls[#controls + 1] = function() cb:SetChecked(get() and true or false) end
    return cb
end

-- Hand-built slider: label and value on one line, the track under it.
-- t = { label, min, max, step (default 0.05), get(), set(v), fmt (default "%.2f"),
-- range() (optional: min, max now, read on every refresh) }.
local SLIDER_W = 240
-- t.show(v): the value's text (else t.fmt), and with t.inline it sits right
-- after the label (the right column has no room past the track). t.mark: a
-- tick on the track at that value (the frame scale's 100%, #219).
local function slider(col, t)
    local parent, step = col.parent, t.step or 0.05
    local fs = label(parent, t.label)
    local value = label(parent, "")
    if t.inline then
        value:SetPoint("LEFT", fs, "RIGHT", 6, 0)
    else
        value:SetPoint("LEFT", fs, "LEFT", SLIDER_W + 12, 0)
    end
    local function show(v)
        if t.show then return t.show(v) end
        return string.format(t.fmt or "%.2f", v)
    end
    place(col, fs, 18, 4)
    local s = CreateFrame("Slider", nil, parent)
    s.label, s.valueText = fs, value
    s:SetSize(SLIDER_W, 16)
    s:SetOrientation("HORIZONTAL")
    s:SetMinMaxValues(t.min, t.max)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT", s, "LEFT", 0, 0)
    track:SetPoint("RIGHT", s, "RIGHT", 0, 0)
    track:SetHeight(6)
    track:SetColorTexture(0.25, 0.25, 0.3, 0.9)
    s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    if t.mark then
        -- The thumb's centre travels from half its width to the track's end
        -- less half its width: the tick sits where the thumb's centre stops.
        local thumb = s:GetThumbTexture()
        local tw = thumb and thumb:GetWidth()
        if type(tw) ~= "number" or tw <= 0 or tw >= SLIDER_W then tw = 32 end
        local f = (t.mark - t.min) / (t.max - t.min)
        local tick = s:CreateTexture(nil, "ARTWORK")
        tick:SetColorTexture(1, 0.82, 0, 0.9)
        tick:SetSize(2, 12)
        tick:SetPoint("CENTER", s, "LEFT", tw / 2 + f * (SLIDER_W - tw), 0)
        s.markTick = tick
    end
    place(col, s, 26, 8)
    s:SetScript("OnValueChanged", function(self, v)
        v = math.floor(v / step + 0.5) * step
        value:SetText(show(v))
        if refreshing then return end
        t.set(v)
    end)
    controls[#controls + 1] = function()
        if t.range then s:SetMinMaxValues(t.range()) end
        local v = t.get()
        s:SetValue(v)
        value:SetText(show(v))
    end
    return s
end

-- Off (and seen to be) or back on: the labels are our own font strings and
-- the radio art has no disabled look, so SetEnabled alone shows nothing (GRF
-- measured both staying bright).
local function dim(widget, isOff, ...)
    widget:SetEnabled(not isOff)
    widget:SetAlpha(isOff and 0.5 or 1)
    local c = isOff and 0.5 or 1
    for i = 1, select("#", ...) do
        local fs = select(i, ...)
        if fs then fs:SetTextColor(c, c, c) end
    end
end

-- A material knob (Glass.TUNABLES) as a slider.
local function tunableSlider(col, t)
    local s = slider(col, { label = t.label, min = t.min, max = t.max,
                            get = function() return Glass.STYLE[t.style] end,
                            set = function(v) GlassUF.Settings.SetTunable(t, v) end })
    s.tunable = t
    return s
end

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------

-- Shipped look back (knobs and font), saved values forgotten.
function Options.ResetLook() GlassUF.Settings.ResetLook() end

-- Close through the panel's own Close (it commits or prompts for other
-- pages' changes), not a bare hide. Close(true) skips the transition back to
-- the Game Menu: plain Close() reopens it from our (tainted) call, and its Esc
-- handler's protected SpellStopCasting is then blamed on us
-- (ADDON_ACTION_FORBIDDEN, measured in game by GlassRaidFrames and by the
-- owner here).
local function closeSettings()
    local sp = rawget(_G, "SettingsPanel")
    if sp and type(sp.Close) == "function" then pcall(sp.Close, sp, true)
    elseif sp and rawget(_G, "HideUIPanel") then pcall(HideUIPanel, sp) end
end

-- Unlock, closing the Settings window, or the movers would sit behind it.
function Options.Unlock()
    if GlassUF.Settings.Unlock() then closeSettings() end
end

-- Preview (#109), closing the Settings window, or the frames would sit behind it.
function Options.Preview()
    if GlassUF.Settings.SetPreview(true) then closeSettings() end
end

local function build()
    local title = label(content, "Glass Unit Frames", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", content, "TOPLEFT", 16, -16)
    local sub = label(content, "Liquid-glass unit frames. Unlock them below to move them. /guf lists the commands.",
        "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 2, -6)

    local left, right = column(16, -72), column(400, -72)

    header(left, "Look")
    -- Following Glass UI (#129): said here, and the look controls are off for the session.
    local suiteStatus = GlassUF.SuiteStatus()
    if suiteStatus then controls.suiteNote = note(left, suiteStatus, 340) end
    -- Where the suite look is set (and Follow turned on or off), when Glass UI
    -- can open it: GRF's button, same label.
    if GlassUF.CanOpenSuite() then
        controls.openSuite = button(content, "Glass UI settings", 160, function() GlassUF.OpenSuite() end)
        place(left, controls.openSuite, 30, 4)
    end
    -- The glass (#102): saved now, built after /reload.
    controls.look = radioRow(left, "Glass", { { "pearl", "Pearl" }, { "clean", "Clean" }, { "classic", "Classic" } },
        function() return (GlassUnitFramesDB and GlassUnitFramesDB.look) or GlassUF.DEFAULT_LOOK end,
        GlassUF.Settings.SetLook, 60, { 0, 84, 168 })
    controls.glassBody = radioRow(left, "Body", { { "clear", "Clear" }, { "smoked", "Smoked" } },
        function() return (GlassUnitFramesDB and GlassUnitFramesDB.glassBody) or "clear" end,
        GlassUF.Settings.SetGlassBody, 60, { 0, 84 })
    note(left, "The glass and its body take effect after /reload.", 340)
    radios(left, "Font", { { "arial", "Arial Narrow" }, { "friz", "Friz Quadrata" } },
        function() return Glass.fontKey end,
        GlassUF.Settings.SetFont)
    -- A bar's empty part (#117): live.
    controls.trackRamp = radioRow(left, "Fade", { { "whole", "Whole bar" }, { "edge", "Past the fill" } },
        function() return (GlassUnitFramesDB and GlassUnitFramesDB.trackRamp) or "whole" end,
        GlassUF.Settings.SetTrackRamp, 60, { 0, 84 })
    left.y = left.y - 6
    for _, t in ipairs(Glass.TUNABLES) do controls["slider_" .. t.key] = tunableSlider(left, t) end
    controls.resetLook = button(content, "Reset look to defaults", 190, function()
        Options.ResetLook()
        controls.refreshAll()
    end)
    place(left, controls.resetLook, 30, 4)
    if GlassUF.following then
        local function off(widget, ...) dim(widget, true, ...) end
        for _, group in ipairs({ controls.look, controls.glassBody, controls.trackRamp }) do
            group.label:SetTextColor(0.5, 0.5, 0.5)
            for _, rb in ipairs(group) do off(rb, rb.label) end
        end
        for _, t in ipairs(Glass.TUNABLES) do
            local sl = controls["slider_" .. t.key]
            off(sl, sl.label, sl.valueText)
        end
        off(controls.resetLook)
    end

    -- Health text per frame: one row each, the formats side by side.
    header(left, "Health text")
    local FORMATS = { { "curhp", "cur" }, { "curmaxhp", "cur/max" }, { "perhp", "%" }, { "curmaxhp_perhp", "both" } }
    local ROWS = { { "player", "Player" }, { "target", "Target" }, { "pet", "Pet" },
                   { "targettarget", "Target of target" }, { "focus", "Focus" }, { "focustarget", "Focus target" } }
    controls.healthRows = {}
    for _, r in ipairs(ROWS) do
        local unit = r[1]
        if Frames.byUnit[unit] and Frames.byUnit[unit].valueText then
            controls.healthRows[unit] = radioRow(left, r[2], FORMATS,
                function() return Frames.HealthFormatOf(unit) end,
                function(kind) return GlassUF.Settings.SetHealthFormat(unit, kind) end,
                100, { 0, 56, 140, 186 })
        end
    end

    -- Portraits per frame (#97): 3D, 2D or none.
    header(left, "Portraits")
    local PORTRAITS = { { "3d", "3D" }, { "2d", "2D" }, { "none", "None" } }
    controls.portraitRows = {}
    for _, r in ipairs({ { "player", "Player" }, { "target", "Target" }, { "pet", "Pet" } }) do
        local unit = r[1]
        if Frames.byUnit[unit] and Frames.byUnit[unit].tile then
            controls.portraitRows[unit] = radioRow(left, r[2], PORTRAITS,
                function() return Frames.PortraitModeOf(unit) end,
                function(mode) return GlassUF.Settings.SetPortraitMode(unit, mode) end,
                100, { 0, 50, 100 })
        end
    end
    note(left, "None narrows the frame; in combat it waits until the fight ends.", 340)

    -- The crowd-control icon (#159): the client's own CC filter, off by default.
    header(left, "Crowd control icon")
    local CC = { { "off", "Off" }, { "portrait", "Portrait" }, { "beside", "Beside" } }
    controls.ccRows = {}
    for _, r in ipairs({ { "target", "Target" }, { "focus", "Focus" } }) do
        local unit = r[1]
        if Frames.byUnit[unit] then
            controls.ccRows[unit] = radioRow(left, r[2], CC,
                function() return GlassUF.Auras.ccMode[unit] or "off" end,
                function(mode) return GlassUF.Settings.SetCCIcon(unit, mode) end,
                100, { 0, 50, 128 })
        end
    end
    note(left, "A stun, fear or root with its timer, picked by the game. Portrait covers it; with none, where it would be.", 340)

    header(right, "Raid mark")
    radios(right, "Placement", { { "name", "Before the name" }, { "top", "On the top edge" }, { "right", "Right of the frame" } },
        function() return Frames.markPos end,
        GlassUF.Settings.SetMark)

    -- The Settings canvas is only ~680 units wide: the right column keeps
    -- its labels short and its choices stacked.
    header(right, "Target level")
    controls.levelRow = radios(right, nil, { { "power", "On the power line" }, { "name", "Before the name" }, { "portrait", "On the portrait" } },
        function() return Frames.levelPos end,
        GlassUF.Settings.SetLevelPosition)

    header(right, "Pet happiness")
    controls.happinessRow = radios(right, nil, { { "left", "Left of the portrait" }, { "right", "Right of the frame" }, { "under", "Under the portrait" } },
        function() return Frames.happinessPos end,
        GlassUF.Settings.SetHappinessPosition)

    header(right, "Blizzard frames")
    controls.hideBlizzard = checkbox(right, "Hide Blizzard's unit frames",
        function() return db().hideBlizzard end,
        function(v) db().hideBlizzard = v end)
    controls.hideBlizzardCast = checkbox(right, "Hide Blizzard's player cast bar",
        function() return db().hideBlizzardCast end,
        function(v) db().hideBlizzardCast = v and true or false end)
    note(right, "Both take effect after a /reload.", 270)

    header(right, "Colours")
    controls.aggroRed = checkbox(right, "Neutral NPCs turn red in a fight",
        function() return Frames.aggroRed end,
        GlassUF.Settings.SetAggroRed)
    note(right, "While they fight you or your group.", 270)
    controls.absorbs = checkbox(right, "Absorb shields on the health bars",
        function() return Frames.absorbs end,
        GlassUF.Settings.SetAbsorbs)

    -- The combat timer (#120): a pill over the player's portrait. Here, not on
    -- the Cast bars page: that page doesn't scroll and is full.
    header(right, "Combat timer")
    controls.combatTimer = checkbox(right, "Show it over your portrait in a fight",
        function() return GlassUF.Timer.enabled end,
        GlassUF.Settings.SetCombatTimer)
    -- Its alert when a fight starts (#186).
    controls.timerGlow = checkbox(right, "Glow on it when a fight starts",
        function() return GlassUF.Timer.glow end,
        GlassUF.Settings.SetTimerGlow)
    controls.timerSound = checkbox(right, "Play a sound when a fight starts",
        function() return GlassUF.Timer.sound end,
        GlassUF.Settings.SetTimerSound)
    -- A taxi flight on the player's cast bar (#148), from Glass Panel's timer.
    controls.flightBar = checkbox(right, "Show a flight on your cast bar",
        function() return GlassUF.Flight.enabled end,
        GlassUF.Settings.SetFlightBar)
    -- A shaman's totems and a hunter's hawks (#224).
    controls.totems = checkbox(right, "Totems and hawks over your frame",
        function() return GlassUF.Totems.enabled end,
        GlassUF.Settings.SetTotems)
    -- The mirror timers (#151): breath, fatigue, feign death.
    controls.mirrorTimers = checkbox(right, "Glass breath and fatigue bars",
        function() return GlassUF.Mirror.enabled end,
        GlassUF.Settings.SetMirrorTimers)

    -- Mana users only: the five-second rule (#94) and the regen segment (#118).
    if GlassUF.FiveSecond.Built() then
        header(right, "Mana")
        controls.fsr = checkbox(right, "Five-second rule on your mana bar",
            function() return GlassUF.FiveSecond.enabled end,
            GlassUF.Settings.SetFiveSecond)
        controls.fsrCombat = checkbox(right, "Five-second rule only in combat",
            function() return GlassUF.FiveSecond.combatOnly end,
            GlassUF.Settings.SetFiveSecondCombatOnly)
        note(right, "A red line drains through the 5 s after a spell that costs mana, while regen is paused.", 270)
        controls.manaRegen = checkbox(right, "Next 2 s of regen past the fill",
            function() return GlassUF.FiveSecond.regen end,
            GlassUF.Settings.SetManaRegen)
        note(right, "A faint segment: the mana the next 2 s will give (less inside the 5 s).", 270)
    end

    header(right, "Cast bars")
    note(right, "On their own page: Glass Unit Frames > Cast bars.", 270)
    -- Here because that page doesn't scroll and is full (#149, #152).
    local Castbar = GlassUF.Castbar
    controls.cast_gcd = checkbox(right, "Global cooldown line on your cast bar",
        function() return Castbar.options.gcd end,
        function(v) GlassUF.Settings.SetCastOption("gcd", v) end)
    controls.cast_range = checkbox(right, "Grey your cast bar out of range",
        function() return Castbar.options.range end,
        function(v) GlassUF.Settings.SetCastOption("range", v) end)

    header(right, "Positions")
    place(right, button(content, "Unlock frames", 190, Options.Unlock), 30, 4)
    controls.preview = place(right, button(content, "Preview all frames", 190, Options.Preview), 30, 4)
    place(right, button(content, "Reset frame positions", 190, GlassUF.Settings.ResetPositions), 30, 4)
    -- The frame groups' sizes (#217): applied when combat ends, if in combat.
    -- The percentage beside the label and a tick at 100% (#219): the value
    -- past the track would be off this column's edge.
    local function percent(v) return string.format("%d%%", math.floor(v * 100 + 0.5)) end
    controls.scalePlayer = slider(right, { label = "Size of your frames:", min = Frames.SCALE_MIN, max = Frames.SCALE_MAX,
        inline = true, show = percent, mark = 1,
        get = function() return Frames.scaleReq.player end,
        set = function(v) GlassUF.Settings.SetFrameScale("player", v) end })
    controls.scaleTarget = slider(right, { label = "Size of the target's frames:", min = Frames.SCALE_MIN, max = Frames.SCALE_MAX,
        inline = true, show = percent, mark = 1,
        get = function() return Frames.scaleReq.target end,
        set = function(v) GlassUF.Settings.SetFrameScale("target", v) end })
    note(right, "The tick is 100%. Yours carries the pet; the target's carries ToT and focus.", 240)
    -- The group layout (#132): player and target beside GRF's centred grid.
    controls.groupLink = checkbox(right, "Beside Glass Raid Frames' grid",
        function() return GlassUF.Link.enabled end,
        GlassUF.Settings.SetGroupLink)
    controls.linkNote = note(right, "", 270)
    controls[#controls + 1] = function()
        local status = GlassUF.Link.Status()
        controls.linkNote:SetText((status == "placing" and "Placing your frame and your target's beside its centred layout.")
            or (status == "waiting" and "While Glass Raid Frames shows its centred layout (healers, by default).")
            or "Off: your own positions.")
    end

    -- Tall enough for the taller column; the scroll bar appears once that
    -- is more than the canvas shows.
    content:SetHeight(math.max(-left.y, -right.y) + 16)
end

--------------------------------------------------------------------------------
-- Cast bars (sub-page, #74)
--------------------------------------------------------------------------------

local castPage = CreateFrame("Frame", "GlassUnitFramesCastOptions")
castPage.name = "Cast bars"
castPage:Hide()   -- or the first visit shows it blank (porting guide)

-- Colour swatches open the client's colour picker (ColorPickerFrame, in the
-- 70338 dump; DinoUF opens it the same way on Forever), above the Settings
-- window (HIGH strata). Cancel puts the colour back as it was, default or set.
local pickerStrata, pickerHooked   -- the picker's own strata while we've raised it
local function openPicker(key, hasAlpha, refresh)
    local cp = rawget(_G, "ColorPickerFrame")
    if not (cp and type(cp.SetupColorPickerAndShow) == "function") then
        GlassUF.API.Fail("colour picker", "no ColorPickerFrame:SetupColorPickerAndShow")
        return false
    end
    local Castbar, S = GlassUF.Castbar, GlassUF.Settings
    local cur = Castbar.colors[key] or Glass.STYLE.tint
    local r0, g0, b0, a0 = cur[1], cur[2], cur[3], cur[4] or 1
    local wasSet = type(db().castColors) == "table" and db().castColors[key] ~= nil
    local function same(x, y) return math.abs(x - y) < 0.001 end
    local edited = false
    local function apply()
        local r, g, b = cp:GetColorRGB()
        local a = 1
        if hasAlpha then a = (cp.GetColorAlpha and cp:GetColorAlpha()) or a0 end
        -- The picker reports its starting colour when it opens: an unchanged
        -- default stays a default (nothing saved), so a later default still
        -- reaches this player. Dragged away and back to it: the override goes
        -- (Codex, #79).
        if not wasSet and same(r, r0) and same(g, g0) and same(b, b0) and same(a, a0) then
            if edited then
                edited = false
                S.SetCastColor(key, nil)
                refresh()
            end
            return
        end
        edited = true
        S.SetCastColor(key, r, g, b, a)
        refresh()   -- this swatch only: a drag calls this many times a second
    end
    -- Above the Settings window (HIGH), and back to its own strata when it
    -- closes: the picker is shared with Blizzard and every addon.
    if not pickerStrata then
        local okS, strata = pcall(cp.GetFrameStrata, cp)
        pickerStrata = okS and strata or "DIALOG"
    end
    if not pickerHooked then   -- once: hooks can't be removed
        pickerHooked = true
        cp:HookScript("OnHide", function(self)
            if pickerStrata then
                pcall(self.SetFrameStrata, self, pickerStrata)
                pickerStrata = nil
            end
        end)
    end
    pcall(cp.SetFrameStrata, cp, "FULLSCREEN_DIALOG")
    local ok = pcall(cp.SetupColorPickerAndShow, cp, {
        r = r0, g = g0, b = b0, opacity = a0, hasOpacity = hasAlpha and true or false,
        swatchFunc = apply, opacityFunc = apply,
        cancelFunc = function()
            if wasSet then S.SetCastColor(key, r0, g0, b0, a0) else S.SetCastColor(key, nil) end
            refresh()
        end,
    })
    return ok
end

-- A colour swatch (a framed square) and its label.
local function swatch(parent, text, key, hasAlpha)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(18, 18)
    local edge = b:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints(b)
    edge:SetColorTexture(0.8, 0.8, 0.8, 1)
    local fill = b:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -2)
    fill:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
    b.fill = fill
    local fs = label(parent, text)
    fs:SetPoint("LEFT", b, "RIGHT", 6, 0)
    local function refresh()
        local c = GlassUF.Castbar.colors[key] or Glass.STYLE.tint
        fill:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
    end
    b:SetScript("OnClick", function() openPicker(key, hasAlpha, refresh) end)
    controls[#controls + 1] = refresh
    return b
end

-- Which bar the per-bar controls act on (the "Settings for" row).
local castUnit = "player"

local function buildCast()
    local Castbar, S = GlassUF.Castbar, GlassUF.Settings
    local title = label(castPage, "Cast bars", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", castPage, "TOPLEFT", 16, -16)
    local sub = label(castPage, "Detach a bar to give it its own glass bar on the screen. Unlock to drag it.",
        "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 2, -6)
    local left, right = column(16, -64, castPage), column(380, -64, castPage)

    controls.castSwatches = {}
    -- Per bar: pick one, then its controls.
    header(left, "Bar")
    local BARS = {}
    for _, o in ipairs({ { "player", "You" }, { "target", "Target" }, { "focus", "Focus" }, { "pet", "Pet" },
                         { "swing", "Swing" } }) do
        if Castbar.bars[o[1]] then BARS[#BARS + 1] = o end
    end
    controls.castBarRow = radioRow(left, "Settings for", BARS,
        function() return castUnit end,
        function(unit) castUnit = unit end,
        84, { 0, 48, 110, 166, 214 })
    controls.castDetach = checkbox(left, "Detached",
        function() return Castbar.IsDetached(castUnit) end,
        function(v)
            S.SetCastDetached(castUnit, v)
            controls.refreshAll()   -- Center follows the mode on this page (Codex, #75)
        end)
    controls.castIcon = radioRow(left, "Spell icon", { { "left", "Left" }, { "right", "Right" }, { "none", "None" } },
        function() return Castbar.IconSide(castUnit) end,
        function(side) S.SetCastIcon(castUnit, side) end,
        84, { 0, 60, 128 })
    -- The swing rows have no spell icon.
    controls[#controls + 1] = function()
        for _, rb in ipairs(controls.castIcon) do rb:SetEnabled(castUnit ~= "swing") end
    end
    controls.castWidth = slider(left, { label = "Width (detached)", min = 80, max = 800, step = 1, fmt = "%d",
        get = function() return (Castbar.SizeOf(castUnit)) end,
        set = function(v) S.SetCastSize(castUnit, v, nil) end })
    controls.castHeight = slider(left, { label = "Height (detached)", min = 12, max = 40, step = 1, fmt = "%d",
        -- A swing row is thin: its own limits (one row's height).
        range = function()
            local lim = (Castbar.LIMITS_FOR[castUnit] or {}).h or Castbar.LIMITS.h
            return lim[1], lim[2]
        end,
        get = function() return select(2, Castbar.SizeOf(castUnit)) end,
        set = function(v) S.SetCastSize(castUnit, nil, v) end })
    controls.castScale = slider(left, { label = "Scale (detached)", min = 0.5, max = 2,
        get = function() return Castbar.ScaleOf(castUnit) end,
        set = function(v) S.SetCastScale(castUnit, v) end })
    local center = button(castPage, "Center horizontally", 190, function() S.CenterCast(castUnit) end)
    place(left, center, 30, 4)
    controls.castCenter = center
    -- Centring moves a detached bar only. The group layout only lifts the bars
    -- (#142): every control stays yours.
    controls[#controls + 1] = function()
        center:SetEnabled(Castbar.IsDetached(castUnit))
    end

    header(left, "Positions")
    place(left, button(castPage, "Unlock frames", 190, Options.Unlock), 30, 4)
    controls.castPreview = place(left, button(castPage, "Preview all bars", 190, Options.Preview), 30, 4)
    note(left, "Drag a detached bar; its panel sets X / Y, size and scale, or Attach.", 340)

    -- The swing timer (#87): ours, and Blizzard's own option (a CVar, clicked only).
    local Swing = GlassUF.Swing
    header(left, "Swing timer")
    controls.swingTimer = checkbox(left, "Glass swing timer (main hand, off hand, ranged)",
        function() return Swing.enabled end,
        function(v) S.SetSwingTimer(v) end)
    local blizz = checkButton("Show Blizzard's swing bars", false, castPage)
    place(left, blizz, 28, 4)
    controls.blizzardSwing = blizz
    -- Its value and state follow the client while the page is open: the CVar
    -- can change elsewhere, and it can't be set in combat (InCombatLockdown is
    -- still false inside PLAYER_REGEN_DISABLED, so the event says which).
    local function syncBlizz(inCombat)
        if inCombat == nil then inCombat = InCombatLockdown() end
        blizz:SetChecked(Swing.BlizzardShown())
        blizz:SetEnabled(not inCombat)
    end
    blizz:SetScript("OnClick", function(self)
        if not InCombatLockdown() then S.SetBlizzardSwing(self:GetChecked() and true or false) end
        syncBlizz()   -- a refused write snaps back
    end)
    controls[#controls + 1] = function() syncBlizz() end
    -- The page's own watcher, whatever the glass rows do (they unregister
    -- their events when turned off: Codex, #88).
    local combatWatch = CreateFrame("Frame")
    GlassUF.API.RegisterEvents(combatWatch, { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "CVAR_UPDATE" })
    combatWatch:SetScript("OnEvent", function(_, event, name)
        if not castPage:IsShown() then return end
        if event == "CVAR_UPDATE" then
            if not GlassUF.API.IsSecret(name) and name == "showSwingTimer" then syncBlizz() end
        else
            syncBlizz(event == "PLAYER_REGEN_DISABLED")
        end
    end)
    controls.combatWatch = combatWatch
    local SWING_SWATCHES = { { "swingMH", "Main hand" }, { "swingOH", "Off hand" }, { "swingRanged", "Ranged" } }
    for i, o in ipairs(SWING_SWATCHES) do
        local sw = swatch(castPage, o[2], o[1])
        local x = (i % 2 == 1) and 4 or 144
        sw:SetPoint("TOPLEFT", castPage, "TOPLEFT", left.x + x, left.y)
        if i % 2 == 0 or i == #SWING_SWATCHES then left.y = left.y - 26 end
        controls.castSwatches[o[1]] = sw
    end

    -- Every bar.
    header(right, "Text")
    controls.castPrecision = slider(right, { label = "Cast time precision", min = 0, max = 3, step = 1, fmt = "%d",
        get = function() return Castbar.precision end,
        set = function(v) S.SetCastPrecision(v) end })
    for _, o in ipairs({ { "totalTime", "Remaining / total time" }, { "targetName", "Spell -> target on your bar" },
                         { "complete", "Flash when a cast completes" } }) do
        local key = o[1]
        controls["cast_" .. key] = checkbox(right, o[2],
            function() return Castbar.options[key] end,
            function(v) S.SetCastOption(key, v) end)
    end

    header(right, "Colours")
    local SWATCHES = { { "spell", "Spell text" }, { "time", "Time text" }, { "cast", "Casting" },
                       { "channel", "Channeling" }, { "complete", "Complete" }, { "failed", "Failed" },
                       { "spark", "Spark", true }, { "background", "Background", true } }
    for i, o in ipairs(SWATCHES) do
        local sw = swatch(castPage, o[2], o[1], o[3])
        -- Two per row.
        local x = (i % 2 == 1) and 4 or 144
        sw:SetPoint("TOPLEFT", castPage, "TOPLEFT", right.x + x, right.y)
        if i % 2 == 0 or i == #SWATCHES then right.y = right.y - 26 end
        controls.castSwatches[o[1]] = sw
    end
    place(right, button(castPage, "Reset colours", 140, function()
        S.ResetCastColors()
        controls.refreshAll()
    end), 30, 4)

    header(right, "Your cast bar")
    local CAST_OPTIONS = { { "latency", "Latency block at the end" }, { "latencyText", "Latency in ms" },
                           { "pushback", "Pushback before the time" }, { "craftCount", "Craft count (3/5)" },
                           { "craftMerge", "One bar for a whole batch" } }
    for _, o in ipairs(CAST_OPTIONS) do
        local key = o[1]
        controls["cast_" .. key] = checkbox(right, o[2],
            function() return Castbar.options[key] end,
            function(v) S.SetCastOption(key, v) end)
    end
end

castPage:SetScript("OnShow", function(self)
    if not self.built then
        -- Built once the frames are (#120): opened while the startup build waits
        -- for combat to end, its picker would offer no bars for the session.
        if not next(GlassUF.Frames.byUnit) then
            if not self.waiting then
                self.waiting = label(castPage, "The frames are built when combat ends: open this page again then.",
                    "GameFontHighlightSmall")
                self.waiting:SetPoint("TOPLEFT", castPage, "TOPLEFT", 16, -16)
            end
            self.waiting:Show()
            return
        end
        if self.waiting then self.waiting:Hide() end
        self.built = true
        buildCast()
    end
    controls.refreshAll()
end)

--------------------------------------------------------------------------------
-- Combat zoom (sub-page, #89)
--------------------------------------------------------------------------------

local zoomPage = CreateFrame("Frame", "GlassUnitFramesZoomOptions")
zoomPage.name = "Combat zoom"
zoomPage:Hide()   -- or the first visit shows it blank (porting guide)

local ZOOM_LABELS = { player = "Your cast bar", target = "Target cast bar", focus = "Focus cast bar",
                      pet = "Pet cast bar", swing = "Swing timer" }

local function buildZoom()
    local Zoom, S = GlassUF.Zoom, GlassUF.Settings
    local title = label(zoomPage, "Combat zoom", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", zoomPage, "TOPLEFT", 16, -16)
    local sub = label(zoomPage, "In combat, a bar glides to its combat spot, bigger, and back home after.",
        "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 2, -6)
    local left, right = column(16, -64, zoomPage), column(380, -64, zoomPage)

    header(left, "Bars")
    controls.zoomBars = {}
    -- Every bar, built or not: the page may first show before a build deferred by combat.
    for _, bar in ipairs(Zoom.BARS) do
        controls.zoomBars[bar] = checkbox(left, ZOOM_LABELS[bar] .. ": zoom in combat",
            function() return Zoom.Enabled(bar) end,
            function(v) S.SetZoom(bar, v) end)
        controls["zoomScale_" .. bar] = slider(left, { label = "Combat scale", min = 0.5, max = 2.5,
            get = function() return Zoom.Entry(bar).scale end,
            set = function(v) S.SetZoomScale(bar, v) end })
    end

    header(right, "This character")
    controls.zoomRole = radios(right, nil, { { "global", "Global" }, { "healer", "Healer" },
                                             { "tank", "Tank" }, { "dps", "DPS" } },
        function() return Zoom.role or "global" end,
        function(r) S.SetZoomRole(r ~= "global" and r or nil) end)
    -- The canvas is ~680 wide and this column starts at 380: text wraps at 280.
    local editing = label(zoomPage, "", "GameFontHighlightSmall")
    editing:SetWidth(280)
    place(right, editing, 30, 4)
    controls.zoomEditing = editing
    controls[#controls + 1] = function()
        local key = Zoom.EditedKey()
        editing:SetText(key == "global" and "Editing the global settings."
            or ("Editing the " .. key .. " settings (this character is a " .. key .. ")."))
    end
    note(right, "A role uses its own settings once you change one; until then, the global ones.", 280)
    note(right, "Pick a role here to edit its settings.", 280)
    header(right, "Combat spots")
    place(right, button(zoomPage, "Unlock frames", 190, Options.Unlock), 30, 4)
    place(right, button(zoomPage, "Preview all bars", 190, Options.Preview), 30, 4)
    note(right, "Each bar that zooms shows a yellow outline at its combat spot: drag it.", 280)
end

zoomPage:SetScript("OnShow", function(self)
    if not self.built then
        self.built = true
        buildZoom()
    end
    controls.refreshAll()
end)

local threatPage = CreateFrame("Frame", "GlassUnitFramesThreatOptions")
threatPage.name = "Threat"
threatPage:Hide()
threatPage:SetScript("OnShow", function(self)
    if not self.built then
        self.built = true
        local T, S = GlassUF.Threat, GlassUF.Settings
        local title = label(self, "Threat", "GameFontNormalHuge")
        title:SetPoint("TOPLEFT", self, "TOPLEFT", 16, -16)
        local left, right = column(16, -56, self), column(380, -56, self)
        controls.threatMode = radios(left, "Display", {
            { "group", "Group combat (default)" }, { "always", "Combat, including solo" }, { "off", "Off" },
        }, T.Mode, S.SetThreatMode)
        controls.threatHideDelay = slider(left, { label = "Hide after combat (seconds)", min = 0, max = 60, step = 1, fmt = "%.0f",
            get = T.HideDelay, set = T.SetHideDelay })
        controls.threatView = radios(left, "View", {
            { "compact", "Compact (click to expand)" }, { "expanded", "Expanded ranking" }, { "auto", "Automatic combat expansion" },
        }, T.Display, T.SetDisplay)
        header(left, "Combat expansion")
        controls.threatExpand = checkbox(left, "Expand in combat for this role", T.Expand, S.SetThreatExpand)
        local role = note(left, "", 300)
        controls[#controls + 1] = function() role:SetText("Editing: " .. T.EditRole() .. ". Choose your character's role on Combat zoom.") end
        note(left, "Changing this selects Automatic. Clicking the plate or collapse chevron saves a fixed view instead.", 300)
        header(right, "Warning sound")
        controls.threatSound = checkbox(right, "Play warning sound (default on)", T.SoundEnabled, S.SetThreatSound)
        controls.threatSoundTank = checkbox(right, "Only when the group has a tank", T.SoundNeedsTank, S.SetThreatSoundNeedsTank)
        note(right, "Boxing Arena Gong. Non-tanks: approaching aggro at 90%. Tanks: threat lead at risk. At most once per warning, with a 5-second cooldown.", 280)
        place(right, button(self, "Test sound", 190, function() GlassUF.API.ThreatSound() end), 30, 4)
        header(right, "Placement")
        place(right, button(self, "Preview compact", 190, function() T.Preview("compact") end), 30, 4)
        place(right, button(self, "Preview window", 190, function() T.Preview("expanded") end), 30, 4)
        place(right, button(self, "End preview", 190, function() T.Preview("off") end), 30, 4)
        place(right, button(self, "Reset threat positions", 190, T.ResetPositions), 30, 4)
        note(right, "Drag either view out of combat, live or in preview. Compact and expanded positions save separately. Resize from the window's upper-left grip. Reset returns both views to the target's right side.", 280)
        note(left, "Rank uses raw threat; % is progress toward pulling aggro. The meter opens away from the target in combat and closes after the delay. Previews work out of combat.", 300)
    end
    controls.refreshAll()
end)

-- Will my DoTs kill it? (#175): its own small page, after Threat.
local dotsPage = CreateFrame("Frame", "GlassUnitFramesDotsOptions")
dotsPage.name = "DoTs"
dotsPage:Hide()
dotsPage:SetScript("OnShow", function(self)
    if not self.built then
        self.built = true
        local o, S = GlassUF.DotView.options, GlassUF.Settings
        local title = label(self, "Will my DoTs kill it?", "GameFontNormalHuge")
        title:SetPoint("TOPLEFT", self, "TOPLEFT", 16, -16)
        local left = column(16, -56, self)
        local function opt(key) return function() return o[key] end, function(v) S.SetDots(key, v) end end
        controls.dotsMarker = checkbox(left, "Marker on the health bar", opt("marker"))
        note(left, "Striped: the health your DoTs still have to take. When it covers the whole bar, they finish the unit.", 520)
        controls.dotsTicks = checkbox(left, "A line per upcoming tick", opt("ticks"))
        controls.dotsIcon = checkbox(left, "Skull when they'll kill it", opt("icon"))
        note(left, "On the portrait (beside the frame without one), once a DoT has been seen ticking.", 520)
        controls.dotsFocus = checkbox(left, "On the focus frame too", opt("focus"))
        note(left, "Your own DoTs only. The estimate errs low: talents, crits and debuffs on the mob aren't counted, and a heal, a shield or a dispel can still save it.", 520)
    end
    controls.refreshAll()
end)

function controls.refreshAll()
    refreshing = true
    for i, fn in ipairs(controls) do
        local ok, err = pcall(fn)
        if not ok then GlassUF.API.Fail("options control " .. i, err) end   -- shows in /guf secrets
    end
    refreshing = false
end

panel:SetScript("OnShow", function(self)
    if not self.built then
        self.built = true
        build()
    end
    controls.refreshAll()
end)

--------------------------------------------------------------------------------
-- Registration
--------------------------------------------------------------------------------

local function register()
    if category or not (Settings and Settings.RegisterCanvasLayoutCategory) then return end
    category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
    Settings.RegisterAddOnCategory(category)
    -- The sub-page, right after the main page (sub-pages register in order).
    if Settings.RegisterCanvasLayoutSubcategory then
        local ok, err = pcall(Settings.RegisterCanvasLayoutSubcategory, category, castPage, castPage.name)
        if not ok then GlassUF.API.Fail("cast bars page", err) end
        ok, err = pcall(Settings.RegisterCanvasLayoutSubcategory, category, zoomPage, zoomPage.name)
        if not ok then GlassUF.API.Fail("combat zoom page", err) end
        ok, err = pcall(Settings.RegisterCanvasLayoutSubcategory, category, threatPage, threatPage.name)
        if not ok then GlassUF.API.Fail("threat page", err) end
        ok, err = pcall(Settings.RegisterCanvasLayoutSubcategory, category, dotsPage, dotsPage.name)
        if not ok then GlassUF.API.Fail("dots page", err) end
    else
        GlassUF.API.Fail("cast bars page", "no Settings subcategory API")
    end
end

-- The state changed from outside the page (the group layout's link): an open page follows.
function Options.Refresh()
    if panel:IsShown() or castPage:IsShown() or threatPage:IsShown() or dotsPage:IsShown() then controls.refreshAll() end
end

-- Open the panel; false when the Settings framework can't (then /guf says where it is).
function Options.Open()
    if not (category and Settings and Settings.OpenToCategory) then return false end
    return pcall(Settings.OpenToCategory, category:GetID()) and true or false
end

local reg = CreateFrame("Frame")
GlassUF.API.RegisterEvents(reg, { "PLAYER_LOGIN" })
reg:SetScript("OnEvent", register)

Options._test = { panel = panel, castPage = castPage, zoomPage = zoomPage, threatPage = threatPage, dotsPage = dotsPage,
                  controls = controls, scroll = scroll,
                  content = content }
