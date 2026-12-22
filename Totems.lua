-- GlassUnitFrames: totem icons (#224). The player's filled totem slots as
-- small glass icons with a swipe and the seconds left: a shaman's totems, and
-- a hunter's hawks (Summon Hawk fills slots 2 and 3 for 18 s). Blizzard draws
-- them in TotemFrame, a child of the PlayerFrame we hide.
--
-- GetTotemInfo is secret when the slot is; GetTotemDuration hands out a
-- duration object that isn't marked so. So nothing is read here that the
-- client may hide: the icon goes straight to SetTexture, the duration to the
-- cooldown, the seconds to SetFormattedText. A slot is empty when its duration
-- says it's zero (GetTotemInfo's haveTotem can stay true with nothing up:
-- EllesmereUI's finding). If that answer is secret, the slot keeps its place
-- and the client picks its opacity.
--
-- Display only: no mouse, so a click there reaches what's under it. Over the
-- body's right end, since the pet frame sits right under the player's. Plain
-- children of the button, so they show and hide in combat.
--
-- Off by default: built and tested offline only.

GlassUF = GlassUF or {}
local API, Glass = GlassUF.API, GlassUF.Glass

local Totems = {}
GlassUF.Totems = Totems

local SLOTS = 4          -- MAX_TOTEMS
local ICON, GAP = 22, 3
local ABOVE = 12         -- over the body: clear of a raid mark on its top edge
local TICK = 0.1
local EVENTS = { "PLAYER_TOTEM_UPDATE", "PLAYER_ENTERING_WORLD" }
local UNKNOWN = "Interface\\Icons\\INV_Misc_QuestionMark"
-- The preview: a hunter's two hawks (Summon Hawk's icon).
local SAMPLE = { icon = 132158, len = 18, slots = { [2] = 0, [3] = 6 } }   -- slot -> seconds already gone

Totems.enabled = false   -- db.totems == true turns it on
local c                  -- host, icons[1..4], ticker, events
local preview = false
local sampleAt           -- GetTime() when the sample's loop started

-- One icon, in the look of the target's auras.
local function buildIcon(host)
    local f = CreateFrame("Frame", nil, host)
    f:SetSize(ICON, ICON)
    local back = f:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints(f)
    back:SetColorTexture(0, 0, 0, 0.6)
    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local cd = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
    cd:SetAllPoints(icon)
    cd:SetDrawBling(false)
    cd:SetDrawEdge(false)
    cd:SetReverse(true)
    cd:SetSwipeColor(0, 0, 0, 0.4)
    cd:SetHideCountdownNumbers(true)   -- our own text, in the addon's font
    -- Over the cooldown, so the swipe doesn't dim them.
    local over = CreateFrame("Frame", nil, f)
    over:SetAllPoints(f)
    over:SetFrameLevel(cd:GetFrameLevel() + 1)
    local edge = over:CreateTexture(nil, "OVERLAY", nil, 1)
    edge:SetAllPoints(over)
    edge:SetTexture(Glass.MEDIA .. "bar_edge")
    edge:SetTextureSliceMargins(8, 8, 8, 8)
    local text = Glass.Font(over, 9, "CENTER")
    text:SetPoint("BOTTOM", f, "BOTTOM", 0, 1)
    f:Hide()
    return { frame = f, icon = icon, cooldown = cd, text = text }
end

-- The seconds left; minutes only when the number is readable.
local function writeTime(i)
    local left = i.duration:GetRemainingDuration()
    if not API.IsSecret(left) and type(left) == "number" and left >= 60 then
        i.text:SetFormattedText("%dm", math.ceil(left / 60))
    else
        i.text:SetFormattedText("%.0f", left)
    end
end

-- A slot's duration, its empty flag and its icon. Nil when it's plainly empty
-- or can't be told.
local function readSlot(slot)
    if preview then
        local gone = SAMPLE.slots[slot]
        if not gone then return nil end
        local d = C_DurationUtil.CreateDuration()
        d:SetTimeFromStart(sampleAt - gone, SAMPLE.len)
        return d, false, SAMPLE.icon
    end
    local d, empty = API.TotemDuration(slot)
    if not d or (not API.IsSecret(empty) and empty) then return nil end
    return d, empty, API.TotemIcon(slot)
end

local function paint(i, d, empty, icon)
    i.duration = d
    -- `icon` may be secret: only a plain nil gets the question mark.
    if not API.IsSecret(icon) and icon == nil then icon = UNKNOWN end
    i.icon:SetTexture(icon)
    i.cooldown:SetCooldownFromDurationObject(d)
    if API.IsSecret(empty) then
        i.frame:SetAlphaFromBoolean(empty, 0, 1)
    else
        i.frame:SetAlpha(1)
    end
    writeTime(i)
end

local function update()
    if not c then return end
    local n = 0
    if Totems.enabled then
        for slot = 1, SLOTS do
            local d, empty, icon = readSlot(slot)
            if d then
                local i = c.icons[n + 1]
                local ok, err = pcall(paint, i, d, empty, icon)
                if ok then
                    n = n + 1
                    i.frame:Show()
                else
                    API.Fail("totem icon", err)
                end
            end
        end
    end
    for k = n + 1, SLOTS do
        c.icons[k].duration = nil
        c.icons[k].frame:Hide()
    end
    c.count = n
    c.host:SetWidth(math.max(1, n * ICON + (n - 1) * GAP))   -- pinned at its right end
    c.host:SetShown(n > 0)
end

local function onUpdate(self, elapsed)
    self.acc = (self.acc or 0) + elapsed
    if self.acc < TICK then return end
    self.acc = 0
    if preview and GetTime() - sampleAt >= SAMPLE.len - SAMPLE.slots[3] then
        sampleAt = GetTime()   -- a hawk's time is up: both again
        update()
        return
    end
    for k = 1, c.count do
        local ok, err = pcall(writeTime, c.icons[k])
        if not ok then API.Fail("totem time", err) end
    end
end

-- Called by Frames.Build for the player's frame. Built even when off, so
-- turning it on later works.
function Totems.Build(b, db)
    Totems.enabled = db.totems == true
    local host = CreateFrame("Frame", nil, b)
    host:SetFrameLevel(b:GetFrameLevel() + 5)
    host:SetSize(1, ICON)
    host:SetPoint("BOTTOMRIGHT", b.body, "TOPRIGHT", -2, ABOVE)   -- the body: it rides the group layout's glide
    host:Hide()
    local icons = {}
    for k = 1, SLOTS do
        icons[k] = buildIcon(host)
        icons[k].frame:SetPoint("LEFT", host, "LEFT", (k - 1) * (ICON + GAP), 0)
    end
    host:SetScript("OnUpdate", onUpdate)   -- runs only while a totem shows
    local ev = CreateFrame("Frame")
    ev:SetScript("OnEvent", update)
    c = { host = host, icons = icons, events = ev, count = 0 }
    if Totems.enabled then API.RegisterEvents(ev, EVENTS) end
    update()
end

-- Settings.SetTotems saves it. Idempotent; false before the build.
function Totems.SetEnabled(on)
    on = on and true or false
    if not c then return false end
    if on == Totems.enabled then return true end
    Totems.enabled = on
    if on then API.RegisterEvents(c.events, EVENTS) else c.events:UnregisterAllEvents() end
    update()
    return true
end

-- Preview mode (#109): two hawks, while the option is on.
function Totems.SetPreview(on)
    preview = on and true or false
    sampleAt = GetTime()
    update()
end

Totems._test = { bar = function() return c end }
