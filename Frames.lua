-- Frames.lua: the secure unit buttons, their glass, and the channel painters.
--
-- Secret-value rule for every painter: values from the client go straight
-- back to the client (StatusBar:SetMinMaxValues/SetValue, SetText,
-- SetFormattedText, AbbreviateNumbers, UnitHealthPercent). Lua never does
-- arithmetic, comparison, concatenation, tostring or a truth test on them.
-- Plain facts we branch on (connected, dead, class, reaction) go through
-- plain(), which drops anything secret.

GlassUF = GlassUF or {}
local API, Glass, Engine = GlassUF.API, GlassUF.Glass, GlassUF.Engine
local Frames = {}
GlassUF.Frames = Frames
Frames.byUnit = {}

local GAP = 3    -- between portrait tile and body

-- Default positions are in WoW's UIParent units, 768 tall at the default UI
-- scale (half-height 384). They are the owner's tested setup (#141): player and
-- target low, at y = -272, their cast bars detached above them.
-- `point` is where each frame sits by default, in screen (UIParent CENTER)
-- offsets for readability. Frames with `anchorTo` are placed RELATIVE to that
-- frame (the offset between the two default points), so moving the target
-- carries its cluster and moving the player carries the pet (#34); DinoUF
-- anchors its unit frames to each other the same way on Forever.
Frames.LAYOUT = {
    player       = { w = 300, h = 62, point = { "CENTER", "UIParent", "CENTER", -304, -272 },
                     portrait = "left", power = true, cast = true, size = "large", groupNumber = true, healPrediction = true,
                     -- SUF-style: the cast bar is a row INSIDE the frame, shown only while
                     -- casting; health and power shrink to make room (the pet frame sits
                     -- right under the player, so nothing may hang below it).
                     castInside = true, healthLoss = true, druidMana = true,
                     indicators = { raidTarget = true, leader = true, masterLoot = true, pvp = true, resting = true },
                     text = { healthRight = "curmaxhp", powerLeft = "perpp", powerRight = "curmaxpp" } },
    target       = { w = 300, h = 62, point = { "CENTER", "UIParent", "CENTER", 304, -272 },
                     portrait = "right", power = true, cast = true, sheen = true, size = "large", auras = true,
                     healPrediction = true, healthLoss = true, combo = true,
                     indicators = { raidTarget = true, leader = true, pvp = true },
                     text = { healthRight = "curmaxhp_perhp", powerLevel = true, powerLeft = "perpp", powerRight = "curmaxpp" } },
    -- Same total width as the player frame and centred on it (portrait 32 + gap 3
    -- + body 330 = 365), 5 px under it (player bottom -303, pet top -308), as the
    -- owner's SUF had it.
    -- Pet and focus cast bars (#76): a 16 px pill, the pet's under its body
    -- (detached ones keep their own spot), the focus's ABOVE it (under it
    -- would cover the ToT row).
    pet          = { w = 330, h = 32, point = { "CENTER", "UIParent", "CENTER", -304, -324 },
                     portrait = "left", power = true, size = "small", text = { healthRight = "curmaxhp" },
                     cast = true, castH = 16,
                     indicators = { raidTarget = true, happiness = true }, anchorTo = "player" },
    -- The target cluster, SUF-style: targettarget and targettargettarget side by
    -- side ABOVE the target body (x 121.5..421.5, top at -241), 12 px up so the
    -- target's raid mark and leader crown (centred on its top edge, up to
    -- -231) stay clear of the row; auras right
    -- under it, the cast bar under the auras, focus above the ToT row.
    targettarget = { w = 180, h = 26, point = { "CENTER", "UIParent", "CENTER", 211.5, -216 },
                     size = "small", ticker = true, text = { healthRight = "curhp" },
                     indicators = { raidTarget = true }, anchorTo = "target" },
    -- Right of targettarget on the same row; name only, as the owner's SUF profile had it.
    targettargettarget = { w = 115, h = 26, point = { "CENTER", "UIParent", "CENTER", 364, -216 },
                     size = "small", ticker = true, nameOnly = true, indicators = { raidTarget = true },
                     anchorTo = "target" },
    -- Above the ToT row (96, 98 from the target), following it; focustarget to its
    -- right (208, -1 from focus), following focus.
    focus        = { w = 210, h = 32, point = { "CENTER", "UIParent", "CENTER", 400, -174 },
                     power = true, size = "small", text = { healthRight = "curhp" },
                     cast = true, castH = 16, castAbove = true,
                     indicators = { raidTarget = true, leader = true }, healPrediction = true, anchorTo = "target" },
    focustarget  = { w = 180, h = 26, point = { "CENTER", "UIParent", "CENTER", 608, -175 },
                     size = "small", ticker = true, text = { healthRight = "curhp" },
                     indicators = { raidTarget = true }, anchorTo = "focus" },
}
Frames.ORDER = { "player", "target", "pet", "targettarget", "targettargettarget", "focus", "focustarget" }

-- Our own colour tables: PowerBarColor / FACTION_BAR_COLORS are FrameXML
-- tables the API dump cannot confirm.
local POWER_COLORS = {
    MANA = { 0.16, 0.56, 1.00 }, RAGE = { 0.90, 0.22, 0.22 },
    ENERGY = { 1.00, 0.85, 0.25 }, FOCUS = { 1.00, 0.55, 0.25 },
}
local HOSTILE, NEUTRAL, FRIENDLY = { 0.85, 0.22, 0.22 }, { 0.92, 0.76, 0.22 }, { 0.26, 0.74, 0.32 }
local GREY, DEFAULT = { 0.50, 0.50, 0.52 }, { 0.56, 0.34, 0.92 }

-- A health or power bar's empty part: the material's colour ramp (in the
-- bar's colour, fading to clear across the bar) at this fraction of its
-- strength. At full strength a 9% mana bar read as half full.
-- The alpha goes on the track's clip frame (it holds only the track), so it
-- multiplies the material's own and /guf track still scales it. Not on the
-- track texture: a texture's SetAlpha drew nothing different in game (#117).
local QUIET_TRACK = 0.25
local function quietTrack(bar)
    if bar.trackClip then bar.trackClip:SetAlpha(QUIET_TRACK) end
end

-- First result of fn(...) if it is plain; nil on error or when secret.
local function plain(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or API.IsSecret(v) then return nil end
    return v
end

-- The player's class and current power token (plain from the start): class
-- resources (#29) are built and shown by them.
local function playerClass()
    local ok, _, class = pcall(UnitClass, "player")
    return ok and class or nil
end

local function playerPowerToken()
    local ok, _, token = pcall(UnitPowerType, "player")
    if not ok or API.IsSecret(token) then return nil end
    return token
end

-- Run a paint step; remember the first failure per step for /guf secrets.
local function attempt(key, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then API.Fail(key, err) end
    return ok
end
Frames.attempt = attempt   -- Castbar.lua paints through it too

-- A neutral NPC fighting you or your group reads red, as Blizzard's nameplate
-- does (#28). Its reaction stays neutral, and UnitSelectionType stays 2 in
-- combat (measured), so: are you on its threat list (any status, so a healer
-- sees their group's fight too), or is it in combat and targeting you. Both
-- through plain(): a secret answer means "don't know", and the NPC stays
-- yellow rather than guessing. An option (on by default).
Frames.aggroRed = true
local function neutralFighting(u)
    if plain(UnitThreatSituation, "player", u) ~= nil then return true end
    -- Targeting you and in combat: attacking you (the first in-game try on a
    -- neutral bat stayed yellow while it was clearly targeting the player).
    return plain(UnitIsUnit, u .. "target", "player") == true and plain(UnitAffectingCombat, u) == true
end

local function unitColor(u)
    if plain(UnitIsConnected, u) == false then return GREY end
    if plain(UnitIsDeadOrGhost, u) == true then return GREY end   -- dead reads as dead even on name-only frames
    if plain(UnitIsPlayer, u) == true then
        local ok, _, classFile = pcall(UnitClass, u)
        if ok then
            local r, g, b = API.ClassColor(classFile)
            if r then return { r, g, b } end
        end
    end
    if plain(UnitIsTapDenied, u) == true then return GREY end
    local reaction = plain(UnitReaction, u, "player")
    if type(reaction) == "number" then
        if reaction <= 3 then return HOSTILE end
        if reaction == 4 then
            if Frames.aggroRed and neutralFighting(u) then return HOSTILE end
            return NEUTRAL
        end
        return FRIENDLY
    end
    return DEFAULT
end

--------------------------------------------------------------------------------
-- Text formats, named after the SUF tags the owner's profile used. Not a tag
-- language: a fixed set, each handing client values (often secret) straight to
-- SetFormattedText / AbbreviateNumbers. LAYOUT[unit].text picks them per slot.
--------------------------------------------------------------------------------

local CLASSIFICATION = { worldboss = "Boss", rareelite = "Rare Elite", elite = "Elite", rare = "Rare" }

-- "12 Elite", "?? Boss", "12" or "" from plain level and classification.
local function levelClass(u)
    local out = ""
    local lvl = plain(UnitLevel, u)
    if type(lvl) == "number" then out = (lvl > 0) and tostring(lvl) or "??" end
    local c = CLASSIFICATION[plain(UnitClassification, u) or ""]
    if c then out = (out ~= "" and (out .. " ") or "") .. c end
    return out
end

-- Power percent, blank when the unit has no power (max plainly 0). For other
-- units max power is secret, so they may still read "0%".
local function powerPct(u)
    if plain(UnitPowerMax, u) == 0 then return nil end
    return API.PowerPercent(u)
end

-- Health formats get (u, hp, maxHp); power formats get (u, pow, maxPow): the
-- painters fetch each value once.
local TEXT = {
    perhp          = function(fs, u) fs:SetFormattedText("%.0f%%", API.HealthPercent(u)) end,
    curhp          = function(fs, u, hp) fs:SetFormattedText("%s", AbbreviateNumbers(hp)) end,
    curmaxhp       = function(fs, u, hp, maxHp)
        fs:SetFormattedText("%s/%s", AbbreviateNumbers(hp), AbbreviateNumbers(maxHp))
    end,
    curmaxhp_perhp = function(fs, u, hp, maxHp)
        fs:SetFormattedText("%s/%s | %.0f%%", AbbreviateNumbers(hp), AbbreviateNumbers(maxHp), API.HealthPercent(u))
    end,
    perpp          = function(fs, u) fs:SetFormattedText("%.0f%%", powerPct(u)) end,
    curpp          = function(fs, u, pow) fs:SetFormattedText("%s", AbbreviateNumbers(pow)) end,
    curmaxpp       = function(fs, u, pow, maxPow)
        fs:SetFormattedText("%s/%s", AbbreviateNumbers(pow), AbbreviateNumbers(maxPow))
    end,
}
Frames.TEXT = TEXT

-- If a format fails (a secret the client would not take, a missing API), fall
-- back to the percent rather than blanking the text.
local FALLBACK = { curhp = "perhp", curmaxhp = "perhp", curmaxhp_perhp = "perhp" }
local KEYS = {}   -- attempt() keys, built once per format

local function paintText(fs, kind, ...)
    if not (fs and kind) then return end
    KEYS[kind] = KEYS[kind] or ("text " .. kind)
    if attempt(KEYS[kind], TEXT[kind], fs, ...) then return end
    local fb = FALLBACK[kind]
    if fb and attempt(KEYS[kind] .. " fallback", TEXT[fb], fs, ...) then return end
    fs:SetText("")
end

-- "(AFK) Name (3)": AFK tag, and the player's raid group number (SUF's
-- [(()afk() )][name][( ()group())]). Name may be secret: formatted by the client.
local function paintName(f, u)
    local afk = (plain(UnitIsAFK, u) == true) and "(AFK) " or ""
    local grp = ""
    if f.layout.groupNumber and plain(IsInRaid) == true then
        local idx = plain(UnitInRaid, u)
        if type(idx) == "number" then
            local ok, _, _, subgroup = pcall(GetRaidRosterInfo, idx)
            if ok and not API.IsSecret(subgroup) and type(subgroup) == "number" then
                grp = " (" .. subgroup .. ")"
            end
        end
    end
    local lvl = ""
    if f.levelText and Frames.LevelPosOf(f) == "name" then
        lvl = levelClass(u)
        if lvl ~= "" then lvl = lvl .. " " end
    end
    f.nameText:SetFormattedText("%s%s%s%s", afk, lvl, GetUnitName(u, false), grp)
end

--------------------------------------------------------------------------------
-- Painters
--------------------------------------------------------------------------------

-- Health just lost (Blizzard's player frame does this): a bar with the
-- health bar's geometry takes the SAME values, only later, inside a clip
-- frame that starts at the health fill's moving edge, so only the part
-- beyond the current health shows. No Lua maths on the secret values.
--   * The RANGE follows at once, so a max-health change (a buff, a level)
--     never shows a false loss; only the value lags.
--   * Throttled, not debounced: the latest value is kept on the frame and one
--     timer applies it LOSS_HOLD later, so under steady damage the red part
--     still catches up every LOSS_HOLD instead of growing for the whole fight.
--   * Snaps with the health bar (new unit), and for dead/offline units.
local LOSS_HOLD = 0.4
local function paintLoss(f, maxHp, hp, snap)
    local interp = (not snap) and Glass.Smooth() or nil
    if not attempt("health loss range", function()
        if interp then f.lossBar:SetMinMaxValues(0, maxHp, interp) else f.lossBar:SetMinMaxValues(0, maxHp) end
    end) then return end
    if snap then
        f.lossPending = nil
        attempt("health loss", function() f.lossBar:SetValue(hp) end)
        return
    end
    f.lossPending = { hp = hp }
    if f.lossTimer then return end
    f.lossTimer = true
    C_Timer.After(LOSS_HOLD, function()
        f.lossTimer = nil
        local p = f.lossPending
        f.lossPending = nil
        -- Only the value: the range is already current (set on every paint).
        if p then
            attempt("health loss", function()
                local i = Glass.Smooth()
                if i then f.lossBar:SetValue(p.hp, i) else f.lossBar:SetValue(p.hp) end
            end)
        end
    end)
end

-- The health bar's colour depends on death and connection as well as class
-- and reaction, so both the name and the health painters apply it: a unit
-- revived (UNIT_HEALTH) must lose its dead grey without waiting for a name event.
-- The absorb segment (#171) is a darker shade of the health colour (owner).
-- The colours are plain tables, never secret.
Frames.ABSORB_SHADE = 0.5
local function healthColor(f, r, g, b)
    f.health:SetStatusBarColor(r, g, b)
    if f.absorbBar then
        local k = Frames.ABSORB_SHADE
        f.absorbBar:SetStatusBarColor(r * k, g * k, b * k)
    end
end

local function paintColor(f, u)
    local c = unitColor(u)
    healthColor(f, c[1], c[2], c[3])
end

Engine.SetPainter("color", function(f)
    if UnitExists(f.unit) then paintColor(f, f.unit) end
end)

Engine.SetPainter("name", function(f)
    local u = f.unit
    if not UnitExists(u) then return end
    if not attempt("name text", paintName, f, u) then f.nameText:SetText("") end
    if f.levelText then
        local lc = levelClass(u)
        local pos = Frames.LevelPosOf(f)
        f.levelText:SetText(pos == "power" and lc or "")
        if f.levelOnTile then f.levelOnTile:SetText(pos == "portrait" and lc or "") end
    end
    paintColor(f, u)
end)

Engine.SetPainter("health", function(f)
    local u = f.unit
    if not UnitExists(u) then f.lossPending = nil return end   -- a pending loss must not land on the next unit
    local hp, maxHp = UnitHealth(u), UnitHealthMax(u)
    attempt("health bar", Glass.SetBar, f.health, maxHp, hp, f.snap)
    if f.lossBar then
        local gone = plain(UnitIsConnected, u) == false or plain(UnitIsDeadOrGhost, u) == true
        paintLoss(f, maxHp, hp, f.snap or gone)
    end
    paintColor(f, u)

    if not f.valueText then return end   -- name-only frames
    if plain(UnitIsConnected, u) == false then f.valueText:SetText("Offline") return end
    if plain(UnitIsDeadOrGhost, u) == true then f.valueText:SetText("Dead") return end

    paintText(f.valueText, Frames.healthFormat[f.unit] or (f.layout.text and f.layout.text.healthRight), u, hp, maxHp)
end)

-- An NPC with no power left (no mana at all: max 0, or drained) shows no
-- power bar or power numbers, instead of "0%" and "0/0" over an empty bar
-- (#27). The level text stays. Other players always show theirs (SUF never
-- hid a target's power bar). For the player and pet, max power is plain, so
-- only a max of 0 hides it (running out of mana must not hide your own bar);
-- for NPCs max is secret, so the client's colour curve decides.
local function paintPowerAlpha(f, u, maxPow)
    local a = 1   -- unknown: show, as before
    if plain(UnitIsPlayer, u) == true and u ~= "player" then
        -- Other players always show their power bar, as SUF does: a warrior
        -- at 0 rage keeps an empty rage bar (it says what they use). Only
        -- NPCs hide an empty one.
        a = 1
    elseif API.IsSecret(maxPow) then
        -- The alpha may be secret too: never truth-test or compare it (that
        -- throws on this client, and the stub cannot catch it). Only its
        -- type decides what to do with it.
        local ok, v = pcall(API.PowerAlpha, u)
        if ok and (API.IsSecret(v) or type(v) == "number") then a = v end
    elseif type(maxPow) == "number" then
        a = (maxPow > 0) and 1 or 0
    end
    for _, region in ipairs(f.powerRegions) do
        if not attempt("power alpha", region.SetAlpha, region, a) then region:SetAlpha(1) end
    end
end

Engine.SetPainter("power", function(f)
    local u = f.unit
    if not (f.power and UnitExists(u)) then return end
    local pow, maxPow = UnitPower(u), UnitPowerMax(u)
    attempt("power bar", Glass.SetBar, f.power, maxPow, pow, f.snap)
    local ok, _, token = pcall(UnitPowerType, u)
    if not ok or API.IsSecret(token) then token = nil end
    local c = (token and POWER_COLORS[token]) or POWER_COLORS.MANA
    f.power:SetStatusBarColor(c[1], c[2], c[3])
    local t = f.layout.text or {}
    paintText(f.powerLeftText, t.powerLeft, u, pow, maxPow)
    paintText(f.powerText, t.powerRight, u, pow, maxPow)
    paintPowerAlpha(f, u, maxPow)
end)

-- SUF's sequence (modules/portrait.lua): clear, set unit, zoom, reset position.
-- Some units get no model at all (#82, measured: an Earthborer's
-- GetModelFileID() was nil, visible, in range): one retry a moment later,
-- then the client's 2D portrait in the tile instead of an empty square. An
-- out-of-range unit gets the 2D portrait too. The next 3D load switches back.
local PORTRAIT_RETRY = 0.3

-- Does the model have a model file? Unreadable (or secret) counts as yes:
-- never swap a working 3D portrait for a guess.
local function hasModel(m)
    local ok, id = pcall(m.GetModelFileID, m)
    if not ok or API.IsSecret(id) then return true end
    return id ~= nil and id ~= 0
end

local function show3D(f)
    f.portrait2D:Hide()
    f.model:Show()
end

-- The client's 2D portrait is a disc in a square: crop to the square inside
-- the circle, so it fills the tile like the 3D one (#84). Set after every
-- SetPortraitTexture, in case it resets the coordinates.
local CROP = 0.15

local function show2D(f, u)
    f.model:ClearModel()
    if attempt("portrait 2D", SetPortraitTexture, f.portrait2D, u) then
        f.portrait2D:SetTexCoord(CROP, 1 - CROP, CROP, 1 - CROP)
        f.model:Hide()
        f.portrait2D:Show()
    end
end

Engine.SetPainter("portrait", function(f)
    local m, u = f.model, f.unit
    if not (m and UnitExists(u)) then return end
    f.portraitToken = (f.portraitToken or 0) + 1   -- a newer paint cancels a pending retry
    if f.portraitMode == "none" then return end      -- no tile (#97)
    if f.portraitMode == "2d" or plain(UnitIsVisible, u) == false then show2D(f, u) return end
    local function load()
        m:ClearModel()
        m:SetUnit(u)
        m:SetPortraitZoom(1)
        m:SetPosition(0, 0, 0)
    end
    if not attempt("portrait", load) then return end
    if hasModel(m) then show3D(f) return end
    local token = f.portraitToken
    C_Timer.After(PORTRAIT_RETRY, function()
        if f.portraitToken ~= token or not UnitExists(u) then return end
        attempt("portrait", load)
        if hasModel(m) then show3D(f) else show2D(f, u) end
    end)
end)

-- Indicators: SUF's default set as the owner's profile kept it (modules/
-- indicators.lua). Every fact read through plain(): a secret never branches.
-- Master looter is shown on the player frame only: IsMasterLooter() answers
-- that directly (Enum.LootMethod is not in the API dump).
local function playerIsMasterLooter()
    return plain(IsMasterLooter) == true
end

-- Raid mark placement (#30): "name" (default, the owner's pick: a slot in
-- front of the name, inside the health bar), "top" (centred on the frame's
-- top edge) or "right" (outside the frame, past the portrait). Whether a mark
-- shows is plain (see the painter), so the name can move for it.
-- The visual on one edge of a button ("left" or "right"): its portrait tile
-- while it shows on that side, else its body. Decorations anchor to it, never
-- to the button, so they ride the group layout's glide with the visuals (#132).
function Frames.EdgeVisual(b, side)
    if b.tile and b.portraitMode ~= "none" and b.layout.portrait == side then return b.tile end
    return b.body
end

Frames.MARK_POSITIONS = { name = true, top = true, right = true }
Frames.markPos = "name"

local function placeMark(b)
    local icon = b.indicators and b.indicators.raidTarget
    if not icon then return end
    icon:ClearAllPoints()
    local pos = Frames.markPos
    if pos == "top" then
        icon:SetPoint("CENTER", b.body, "TOP", 0, 0)
    elseif pos == "right" then
        -- Past the pet's happiness icon when that is on the right too.
        local happy = b.indicators.happiness
        if happy and Frames.happinessPos == "right" then
            icon:SetPoint("LEFT", happy, "RIGHT", 4, 0)
        else
            icon:SetPoint("LEFT", Frames.EdgeVisual(b, "right"), "RIGHT", 4, 0)
        end
    else
        icon:SetPoint("LEFT", b.health, "LEFT", b.namePad or 5, 0)
    end
end

-- The name's left edge: the bar's padding, or just past a shown mark.
local function anchorName(b, marked)
    local fs, pad = b.nameText, b.namePad or 5
    local icon = b.indicators and b.indicators.raidTarget
    fs:ClearAllPoints()
    if marked and icon and Frames.markPos == "name" then
        fs:SetPoint("LEFT", icon, "RIGHT", 3, 0)
    else
        fs:SetPoint("LEFT", b.health, "LEFT", pad, 0)
    end
    if b.valueText then
        fs:SetPoint("RIGHT", b.valueText, "LEFT", -6, 0)
    else
        fs:SetPoint("RIGHT", b.health, "RIGHT", -pad, 0)
    end
end

-- Health text per frame (#46): one of the fixed formats, overriding the
-- layout's default. Frames without a value text (name-only) have none.
Frames.HEALTH_FORMATS = { "curhp", "curmaxhp", "perhp", "curmaxhp_perhp" }
local HEALTH_FORMAT_OK = {}
for _, k in ipairs(Frames.HEALTH_FORMATS) do HEALTH_FORMAT_OK[k] = true end
Frames.healthFormat = {}

function Frames.HealthFormatOf(unit)
    local L = Frames.LAYOUT[unit]
    return Frames.healthFormat[unit] or (L and L.text and L.text.healthRight)
end

function Frames.SetHealthFormat(unit, kind)
    local b = Frames.byUnit[unit]
    if not (HEALTH_FORMAT_OK[kind] and b and b.valueText) then return false end
    Frames.healthFormat[unit] = kind
    Engine.RepaintChannel("health", function(f) return f.unit == unit end)
    return true
end

-- Where the level goes (#46), on frames that show one (the target): "power"
-- (the power line, default), "name" (before the name) or "portrait".
Frames.LEVEL_POSITIONS = { power = true, name = true, portrait = true }
Frames.levelPos = "power"

-- Where a frame's level goes now: "portrait" with no tile shown (#97) means
-- the power line; the saved choice comes back with the tile.
function Frames.LevelPosOf(b)
    if Frames.levelPos == "portrait" and b.portraitMode == "none" then return "power" end
    return Frames.levelPos
end

local function placeLevel(b)
    if not b.levelText then return end
    b.powerLeftText:ClearAllPoints()
    if Frames.LevelPosOf(b) == "power" then
        b.powerLeftText:SetPoint("LEFT", b.levelText, "RIGHT", 6, 0)
    else
        b.powerLeftText:SetPoint("LEFT", b.power, "LEFT", 7, 0)
    end
    b.powerLeftText:SetPoint("RIGHT", b.powerText, "LEFT", -6, 0)
end

function Frames.SetLevelPosition(pos)
    if not Frames.LEVEL_POSITIONS[pos] then return false end
    Frames.levelPos = pos
    for _, b in pairs(Frames.byUnit) do placeLevel(b) end
    Engine.RepaintChannel("name")
    return true
end

function Frames.SetAggroRed(on)
    Frames.aggroRed = on and true or false
    Engine.RepaintChannel("color")
end

-- Absorb shields on the health bars (#171): on by default.
Frames.absorbs = true
function Frames.SetAbsorbs(on)
    Frames.absorbs = on and true or false
    Engine.RepaintChannel("absorb")
end

-- Pet happiness placement: "left" (default, the owner's pick: left of the
-- pet's portrait, which sits at the frame's left edge), "right" (right of
-- the frame, where Blizzard's PetFrame shows it) or "under" (under the portrait).
Frames.HAPPINESS_POSITIONS = { left = true, right = true, under = true }
Frames.happinessPos = "left"

local function placeHappiness(b)
    local icon = b.indicators and b.indicators.happiness
    if not icon then return end
    icon:ClearAllPoints()
    -- The tile only while it shows (#97: none hides it).
    local anchor = (b.tile and b.portraitMode ~= "none") and b.tile or b.body
    local pos = Frames.happinessPos
    if pos == "right" then
        icon:SetPoint("LEFT", Frames.EdgeVisual(b, "right"), "RIGHT", 4, 0)
    elseif pos == "under" then
        icon:SetPoint("TOP", anchor, "BOTTOM", 0, -3)
    else
        icon:SetPoint("RIGHT", anchor, "LEFT", -4, 0)
    end
end

function Frames.SetHappinessPosition(pos)
    if not Frames.HAPPINESS_POSITIONS[pos] then return false end
    Frames.happinessPos = pos
    for _, b in pairs(Frames.byUnit) do
        placeHappiness(b)
        placeMark(b)   -- a right-hand mark steps past a right-hand happiness icon
    end
    return true
end

-- Switch the placement live (out of combat or in: nothing here is secure).
function Frames.SetMarkPosition(pos)
    if not Frames.MARK_POSITIONS[pos] then return false end
    Frames.markPos = pos
    for _, b in pairs(Frames.byUnit) do
        placeMark(b)
        local icon = b.indicators and b.indicators.raidTarget
        if b.nameText then anchorName(b, icon and icon:IsShown() or false) end
    end
    return true
end

-- Hunter pet happiness: 1 unhappy, 2 content, 3 happy (the cells of
-- UI-PetHappiness, as Blizzard's PetFrame and SUF use them). The legacy
-- GetPetHappiness global is gone on Forever (DinoUF), but C_PetInfo has it.
-- Only for a hunter's pet (HasPetUI's second return), never a warlock's
-- demon. Plain values only; anything else hides the icon.
local HAPPINESS_CELLS = { { 0.375, 0.5625 }, { 0.1875, 0.375 }, { 0, 0.1875 } }
local function isHunterPet()
    local hasUI = rawget(_G, "HasPetUI")
    if hasUI then
        local ok, _, hunter = pcall(hasUI)
        return ok and not API.IsSecret(hunter) and hunter == true
    end
    -- No HasPetUI: fail closed on anything but a hunter's own pet.
    local ok, _, class = pcall(UnitClass, "player")
    return ok and class == "HUNTER"
end

local function petHappiness()
    if not isHunterPet() then return nil end
    local ci = rawget(_G, "C_PetInfo")
    local h = ci and plain(ci.GetPetHappiness)
    if type(h) == "number" then return h end
    return nil
end

-- Rogues always; druids only in cat form (energy). Alphas straight from the
-- client's curves; a failure leaves the pips empty, never stuck full.
Engine.SetPainter("combo", function(f)
    local c = f.combo
    if not c then return end
    -- The class is fixed at build; a dead target shows no points (DinoUF: no
    -- stale pips on a corpse).
    local active = UnitExists(f.unit) and plain(UnitIsDeadOrGhost, f.unit) ~= true
        and (c.class == "ROGUE" or (c.class == "DRUID" and playerPowerToken() == "ENERGY"))
    c.holder:SetShown(active and true or false)
    if not active then return end
    for i, pip in ipairs(c.pips) do
        local ok, a = pcall(API.ComboAlpha, i)
        if ok and (API.IsSecret(a) or type(a) == "number") then
            if not attempt("combo pip", pip.SetAlpha, pip, a) then pip:SetAlpha(0) end
        else
            pip:SetAlpha(0)
        end
    end
end)

-- Shown while the druid's current power isn't mana. Values straight to the
-- bar; neither the current nor the max mana is read in Lua.
Engine.SetPainter("druidmana", function(f)
    local d = f.druidMana
    if not d then return end
    local token = playerPowerToken()
    local active = token ~= nil and token ~= "MANA"
    d.host:SetShown(active)
    if not active then return end
    attempt("druid mana", Glass.SetBar, d.bar, UnitPowerMax("player", 0), UnitPower("player", 0), f.snap)
end)

Engine.SetPainter("happiness", function(f)
    local icon = f.indicators and f.indicators.happiness
    if not icon then return end
    local cell = UnitExists(f.unit) and HAPPINESS_CELLS[petHappiness()]
    if cell then
        icon:SetTexCoord(cell[1], cell[2], 0, 0.359375)
        icon:Show()
    else
        icon:Hide()
    end
end)

Engine.SetPainter("indicators", function(f)
    local ind, u = f.indicators, f.unit
    if not (ind and UnitExists(u)) then return end
    if ind.raidTarget then
        -- The mark index is SECRET for other units on Forever (measured: mark=S
        -- on a marked target). SetRaidTargetIconTexture does the texcoord maths
        -- in Lua, which a secret would break; SetSpriteSheetCell lets the
        -- client pick the cell from the index itself. The marker texture is a
        -- 4x4 sheet with marks 1-8 in reading order, as Blizzard's maths assumes.
        local okIdx, idx = pcall(GetRaidTargetIndex, u)
        local icon = ind.raidTarget
        if okIdx and (API.IsSecret(idx) or type(idx) == "number") then
            if pcall(icon.SetSpriteSheetCell, icon, idx, 4, 4) then icon:Show() else icon:Hide() end
        else
            icon:Hide()   -- plain nil: no mark
        end
        -- The name makes room for the mark only while one shows ("name" mode).
        if f.nameText then anchorName(f, icon:IsShown()) end
    end
    if ind.leader then
        if plain(UnitIsGroupLeader, u) == true then
            ind.leader:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
            ind.leader:Show()
        elseif plain(UnitIsGroupAssistant, u) == true then
            ind.leader:SetTexture("Interface\\GroupFrame\\UI-Group-AssistantIcon")
            ind.leader:Show()
        else
            ind.leader:Hide()
        end
    end
    if ind.masterLoot then
        local show = playerIsMasterLooter()
        -- Sit right of the leader icon when it shows, else take the corner itself.
        ind.masterLoot:ClearAllPoints()
        if ind.leader and ind.leader:IsShown() then
            ind.masterLoot:SetPoint("LEFT", ind.leader, "RIGHT", 2, 0)
        else
            ind.masterLoot:SetPoint("CENTER", f.indCorner.anchor, "TOPLEFT", f.indCorner.x, 0)
        end
        ind.masterLoot:SetShown(show)
    end
    if ind.resting then
        ind.resting:SetShown(plain(IsResting) == true)
    end
    if ind.pvp then
        local faction = plain(UnitFactionGroup, u)
        if plain(UnitIsPVPFreeForAll, u) == true then
            ind.pvp:SetTexture("Interface\\TargetingFrame\\UI-PVP-FFA")
            ind.pvp:Show()
        elseif (faction == "Alliance" or faction == "Horde") and plain(UnitIsPVP, u) == true then
            ind.pvp:SetTexture("Interface\\TargetingFrame\\UI-PVP-" .. faction)
            ind.pvp:Show()
        else
            ind.pvp:Hide()
        end
    end
end)

-- Incoming heals: values straight to the bar, snapped (an eased cancelled
-- heal would leave a residue). Cleared for offline/dead units, and whenever
-- the read fails, so a previous unit's heal never lingers.
local function clearHeal(f) f.healPred:SetMinMaxValues(0, 1); f.healPred:SetValue(0) end

local function paintHeal(f, u)
    local incoming, maxHealth = API.IncomingHeals(u, f.healCalc)
    Glass.SetBar(f.healPred, maxHealth, incoming, true)
end

Engine.SetPainter("heal", function(f)
    local u = f.unit
    if not (f.healCalc and UnitExists(u)) then return end
    if plain(UnitIsConnected, u) == false or plain(UnitIsDeadOrGhost, u) == true then
        clearHeal(f)
        return
    end
    if not attempt("heal prediction", paintHeal, f, u) then clearHeal(f) end
end)

-- Absorb shields left (#171): the client's total straight to the bar, snapped.
-- Both values are secret (measured), so the only Lua checks are on type and
-- secrecy: a plain non-number (nil for a unit the client can't read) clears.
local function clearAbsorb(f) f.absorbBar:SetMinMaxValues(0, 1); f.absorbBar:SetValue(0) end

local function readable(v) return API.IsSecret(v) or type(v) == "number" end

local function paintAbsorb(f, u)
    local absorbs, maxHealth = API.TotalAbsorbs(u)
    if not (readable(absorbs) and readable(maxHealth)) then clearAbsorb(f) return end
    Glass.SetBar(f.absorbBar, maxHealth, absorbs, true)
end

Engine.SetPainter("absorb", function(f)
    local u = f.unit
    if not (f.absorbBar and UnitExists(u)) then return end
    if not Frames.absorbs or plain(UnitIsConnected, u) == false or plain(UnitIsDeadOrGhost, u) == true then
        clearAbsorb(f)
        return
    end
    if not attempt("absorbs", paintAbsorb, f, u) then clearAbsorb(f) end
end)

--------------------------------------------------------------------------------
-- Preview (#109): sample data on a frame, plain values only
--------------------------------------------------------------------------------

-- Each frame's sample: a name, a colour (or a class), level, health and power.
Frames.SAMPLES = {
    target = { name = "Sample Target", color = HOSTILE, level = "60 Elite", hp = 8400, maxHp = 12000,
               pow = 2700, maxPow = 6000, mark = 8 },
    focus = { name = "Sample Focus", color = FRIENDLY, level = "60", hp = 7650, maxHp = 9000, pow = 3600, maxPow = 6000 },
    pet = { name = "Sample Pet", color = FRIENDLY, level = "58", hp = 2700, maxHp = 3000, pow = 1400, maxPow = 2000 },
    targettarget = { name = "Sample ToT", class = "PRIEST", hp = 4000, maxHp = 4000 },
    targettargettarget = { name = "Sample ToTT", class = "MAGE", hp = 3500, maxHp = 3500 },
    focustarget = { name = "Sample Focus Target", class = "WARRIOR", hp = 5000, maxHp = 6000 },
}

-- Frames.TEXT's formats, from plain numbers.
local function pct(cur, max) return max > 0 and cur / max * 100 or 0 end
local SAMPLE_TEXT = {
    perhp = function(fs, cur, max) fs:SetFormattedText("%.0f%%", pct(cur, max)) end,
    curhp = function(fs, cur) fs:SetText(AbbreviateNumbers(cur)) end,
    curmaxhp = function(fs, cur, max) fs:SetFormattedText("%s/%s", AbbreviateNumbers(cur), AbbreviateNumbers(max)) end,
    curmaxhp_perhp = function(fs, cur, max)
        fs:SetFormattedText("%s/%s | %.0f%%", AbbreviateNumbers(cur), AbbreviateNumbers(max), pct(cur, max))
    end,
}
SAMPLE_TEXT.perpp, SAMPLE_TEXT.curpp, SAMPLE_TEXT.curmaxpp = SAMPLE_TEXT.perhp, SAMPLE_TEXT.curhp, SAMPLE_TEXT.curmaxhp

local function sampleText(fs, kind, cur, max)
    if not fs then return end
    local fn = kind and SAMPLE_TEXT[kind]
    if fn then fn(fs, cur, max) else fs:SetText("") end
end

-- The portrait in the frame's applied mode: the player's model (or 2D
-- portrait), as SUF's config mode does; nothing with no tile.
local function samplePortrait(f)
    if not f.model then return end
    f.portraitToken = (f.portraitToken or 0) + 1   -- a pending real retry never lands
    if f.portraitMode == "none" then return end
    if f.portraitMode == "2d" then show2D(f, "player") return end
    if attempt("portrait", function()
        f.model:ClearModel()
        f.model:SetUnit("player")
        f.model:SetPortraitZoom(1)
        f.model:SetPosition(0, 0, 0)
    end) then show3D(f) end
end

Frames.SamplePortrait = samplePortrait

-- The whole sample (the portrait too with `portrait`: a model load, so only
-- when the preview starts or the portrait channel asks).
function Frames.PaintSample(f, portrait)
    local s = Frames.SAMPLES[f.unit]
    if not s then return end
    local col = s.color
    if s.class then
        local r, g, b = API.ClassColor(s.class)
        col = r and { r, g, b } or FRIENDLY
    end
    Glass.SetBar(f.health, s.maxHp, s.hp, true)
    healthColor(f, col[1], col[2], col[3])
    -- A real loss already queued applies nothing (its timer reads lossPending).
    f.lossPending = nil
    if f.lossBar then
        f.lossBar:SetMinMaxValues(0, s.maxHp)
        f.lossBar:SetValue(s.maxHp * 0.8)
    end
    if f.healPred then Glass.SetBar(f.healPred, s.maxHp, s.maxHp * 0.15, true) end
    if f.absorbBar then Glass.SetBar(f.absorbBar, s.maxHp, Frames.absorbs and s.maxHp * 0.2 or 0, true) end
    local pos = f.levelText and Frames.LevelPosOf(f)
    local lvl = (pos == "name" and s.level) and (s.level .. " ") or ""
    f.nameText:SetFormattedText("%s%s", lvl, s.name)
    if f.levelText then
        f.levelText:SetText(pos == "power" and s.level or "")
        if f.levelOnTile then f.levelOnTile:SetText(pos == "portrait" and s.level or "") end
    end
    sampleText(f.valueText, Frames.healthFormat[f.unit] or (f.layout.text and f.layout.text.healthRight), s.hp, s.maxHp)
    if f.power and s.maxPow then
        Glass.SetBar(f.power, s.maxPow, s.pow, true)
        local pc = POWER_COLORS.MANA
        f.power:SetStatusBarColor(pc[1], pc[2], pc[3])
        local t = f.layout.text or {}
        sampleText(f.powerLeftText, t.powerLeft, s.pow, s.maxPow)
        sampleText(f.powerText, t.powerRight, s.pow, s.maxPow)
        for _, region in ipairs(f.powerRegions) do region:SetAlpha(1) end
    end
    if f.dotMarker then GlassUF.DotView.PaintSample(f, s) end
    if portrait then samplePortrait(f) end
    local ind = f.indicators
    if ind then
        if ind.raidTarget then
            if s.mark and pcall(ind.raidTarget.SetSpriteSheetCell, ind.raidTarget, s.mark, 4, 4) then
                ind.raidTarget:Show()
            else
                ind.raidTarget:Hide()
            end
            anchorName(f, ind.raidTarget:IsShown())
        end
        for _, k in ipairs({ "leader", "masterLoot", "pvp", "resting" }) do
            if ind[k] then ind[k]:Hide() end
        end
        if ind.happiness then
            local cell = HAPPINESS_CELLS[3]
            ind.happiness:SetTexCoord(cell[1], cell[2], 0, 0.359375)
            ind.happiness:Show()
        end
    end
    -- Combo points (rogue, druid): three of five.
    if f.combo then
        f.combo.holder:Show()
        for i, pip in ipairs(f.combo.pips) do pip:SetAlpha(i <= 3 and 1 or 0) end
    end
end

-- The player's druid mana strip, shown at 60% whatever the form.
function Frames.PaintDruidManaSample(f)
    local d = f.druidMana
    if not d then return end
    d.host:Show()
    Glass.SetBar(d.bar, 100, 60, true)
end

--------------------------------------------------------------------------------
-- Building
--------------------------------------------------------------------------------

-- Positions (#34). Every frame sits CENTER-on-CENTER: on its leader (anchorTo)
-- or on UIParent. Saved as { "CENTER", relName, "CENTER", x, y } where relName
-- is "UIParent" or a unit name. Older saves (any point, on UIParent) are still
-- honoured until the frame is moved again. Positions change only through
-- Frames.SetPosition, out of combat: nothing starts the client's own drag on a
-- protected frame (a drag combat interrupts can't be stopped; porting guide).

-- Frame scale (#217, docs/FRAME-SCALE-PLAN.md): one per group, a leader and
-- the frames riding it (player: pet; target: ToT, ToTT, focus, focus target).
-- `scaleReq` is what was asked (and saved), `scaleApplied` what the buttons
-- carry now: in combat a change waits, and every conversion uses the applied
-- one. Units: a save on UIParent is in UIParent units (applied divided by the
-- scale, since SetPoint offsets are in the button's own units); a save on the
-- leader is in design units (scale 1), applied raw, so a cluster scales
-- around its leader. The API below (PositionOf, SetPosition, SavePosition)
-- speaks UIParent units either way.
Frames.SCALE_MIN, Frames.SCALE_MAX = 0.5, 2
Frames.scaleReq = { player = 1, target = 1 }
Frames.scaleApplied = { player = 1, target = 1 }

-- A frame's group: the leader at the root of its anchors, from LAYOUT (it
-- works inside build, before byUnit is filled).
function Frames.GroupOf(unit)
    local L = Frames.LAYOUT[unit]
    if not L then return nil end
    while L.anchorTo do
        unit = L.anchorTo
        L = Frames.LAYOUT[unit]
    end
    return unit
end

function Frames.ScaleOf(unit)
    local g = Frames.GroupOf(unit)
    return (g and Frames.scaleApplied[g]) or 1
end

-- A scale we accept, clamped to the range and rounded to 0.05; nil for junk.
function Frames.NormalizeScale(s)
    if type(s) ~= "number" or API.IsSecret(s) or s ~= s or s == math.huge or s == -math.huge then return nil end
    s = math.max(Frames.SCALE_MIN, math.min(Frames.SCALE_MAX, s))
    return math.floor(s * 20 + 0.5) / 20
end

-- The default offset from the leader's default point (or the screen centre).
local function defaultOffset(unit)
    local L = Frames.LAYOUT[unit]
    local lead = L.anchorTo and Frames.LAYOUT[L.anchorTo]
    if lead then return L.point[4] - lead.point[4], L.point[5] - lead.point[5] end
    return L.point[4], L.point[5]
end

-- Offsets beyond this are nonsense (the UI is ~1400 x 768 units) and ±inf
-- would poison the SavedVariables file.
local MAX_OFFSET = 4096
local function sane(v)
    return type(v) == "number" and not API.IsSecret(v) and v == v and v > -MAX_OFFSET and v < MAX_OFFSET
end

local VALID_POINT = { CENTER = true, TOP = true, BOTTOM = true, LEFT = true, RIGHT = true,
                      TOPLEFT = true, TOPRIGHT = true, BOTTOMLEFT = true, BOTTOMRIGHT = true }

-- A saved entry we can apply, or nil: one malformed save must not abort the
-- build of every frame after it.
local function validSaved(unit)
    local p = Frames.db.pos[unit]
    if type(p) ~= "table" then return nil end
    if not (VALID_POINT[p[1]] and VALID_POINT[p[3]]) then return nil end
    if not (sane(p[4]) and sane(p[5])) then return nil end
    local rel = p[2]
    if rel ~= "UIParent" and not (Frames.byUnit[rel] and rel == Frames.LAYOUT[unit].anchorTo) then return nil end
    return p
end

local function relFrame(name)
    if name == "UIParent" then return UIParent end
    return Frames.byUnit[name]
end

-- An anchor point's vertical part: "TOP", "BOTTOM" or "" (the middle).
local function vertical(pt)
    return (pt:find("TOP") and "TOP") or (pt:find("BOTTOM") and "BOTTOM") or ""
end

-- The group layout's place first (#132: a session-only override, the save
-- set aside), else the save, else the default. Out of combat. The layout
-- sets only the horizontal place (GlassUI#32: lower, the player landed on the
-- chat): the frame keeps its own anchor's vertical part, and so its height.
-- The scale (#217): offsets on UIParent are divided by it, a leader-relative
-- one is applied raw (see Frames.scaleReq).
local function applyPosition(b)
    local Link = GlassUF.Link
    Link.Snap(b)
    local p = validSaved(b.unit)
    local s = Frames.ScaleOf(b.unit)
    b:ClearAllPoints()
    local lx = Link.PointOf(b.unit)
    if lx then
        local own = p or b.layout.point   -- a leader's own place is always on UIParent
        local v, rv = vertical(own[1]), vertical(own[3])
        b:SetPoint(v == "" and "CENTER" or v, UIParent, rv .. "LEFT", lx / s, own[5] / s)
        return
    end
    if p then
        local k = p[2] == "UIParent" and s or 1
        b:SetPoint(p[1], relFrame(p[2]), p[3], p[4] / k, p[5] / k)
        return
    end
    local lead = b.layout.anchorTo and Frames.byUnit[b.layout.anchorTo]
    local x, y = defaultOffset(b.unit)
    if lead then
        b:SetPoint("CENTER", lead, "CENTER", x, y)
    else
        local L = b.layout.point
        b:SetPoint(L[1], UIParent, L[3], L[4] / s, L[5] / s)
    end
end

-- Re-place one built frame where it belongs now (the group layout's link).
function Frames.ApplyPosition(unit)
    local b = Frames.byUnit[unit]
    if b then applyPosition(b) end
end

-- A leader's own centre x, from UIParent's left edge: where its save (or its
-- default) puts it, the group layout aside (#132: how far the layout moved it).
local function across(pt) return (pt:find("LEFT") and -1) or (pt:find("RIGHT") and 1) or 0 end
function Frames.OwnCenterX(unit)
    local b = Frames.byUnit[unit]
    local W = UIParent:GetWidth()
    if not b or type(W) ~= "number" or API.IsSecret(W) then return nil end
    local own = validSaved(unit) or b.layout.point
    return Frames.ClampCenterX(unit, W * (across(own[3]) + 1) / 2 + own[4] - across(own[1]) * Frames.ScaledWidthOf(unit) / 2)
end

-- A centre x (from UIParent's left edge) kept on screen, as the client's
-- clamp keeps the button (SetClampedToScreen): the linked place and the own
-- place are measured the same way, so the dx announced is the real move
-- (Codex, #218). A frame wider than the screen is left alone.
function Frames.ClampCenterX(unit, x)
    local w, W = Frames.ScaledWidthOf(unit), UIParent:GetWidth()
    if type(x) ~= "number" or not w or type(W) ~= "number" or API.IsSecret(W) or W < w then return x end
    return math.max(w / 2, math.min(W - w / 2, x))
end

-- Does a follower ride its leader (its default, or a save on the leader),
-- rather than sit where it was saved on the screen?
function Frames.RidesLeader(unit)
    local p = validSaved(unit)
    return not p or p[2] ~= "UIParent"
end

-- A button's width as built: the body, plus the portrait tile while it shows.
function Frames.WidthOf(unit)
    local b = Frames.byUnit[unit]
    if not b then return nil end
    local L = b.layout
    return L.w + ((b.tile and b.portraitMode ~= "none") and (L.h + GAP) or 0)
end

-- The same in UIParent units: times its group's applied scale (#217).
function Frames.ScaledWidthOf(unit)
    local w = Frames.WidthOf(unit)
    return w and w * Frames.ScaleOf(unit)
end

-- What a frame's position is relative to: its leader's unit, or "UIParent";
-- and that frame. SetPosition always places it there.
function Frames.AnchorOf(unit)
    local b = Frames.byUnit[unit]
    local rel = (b and b.layout.anchorTo) or "UIParent"
    return rel, relFrame(rel)
end

-- A save in the current form: CENTER on what the frame is anchored to now.
local function canonical(unit, p)
    return p and p[1] == "CENTER" and p[3] == "CENTER" and p[2] == Frames.AnchorOf(unit)
end

-- Where a frame is: CENTER offsets from its anchor (see AnchorOf), and that
-- anchor's name. An older save (another point, or a follower saved on the
-- screen) is measured from the live rects; nil when they aren't laid out, so
-- a nudge never invents a position.
-- How many UIParent units one stored unit is: 1 on UIParent, the scale on a
-- leader (#217).
local function storedUnit(unit, rel)
    return rel == "UIParent" and 1 or Frames.ScaleOf(unit)
end

-- A region's centre in UIParent units, or nil.
local function centreOf(r)
    local x, y = r:GetCenter()
    local e, u = r:GetEffectiveScale(), UIParent:GetEffectiveScale()
    if type(x) ~= "number" or type(y) ~= "number" or type(e) ~= "number" or type(u) ~= "number" or u <= 0 then
        return nil
    end
    local k = e / u   -- exactly 1 for an unscaled frame
    return x * k, y * k
end

-- In UIParent units at any scale (#217).
function Frames.PositionOf(unit)
    local b = Frames.byUnit[unit]
    if not b then return nil end
    local rel, rf = Frames.AnchorOf(unit)
    local k = storedUnit(unit, rel)
    local p = validSaved(unit)
    if canonical(unit, p) then return p[4] * k, p[5] * k, rel end
    if not p then
        local x, y = defaultOffset(unit)
        return x * k, y * k, rel
    end
    local bx, by = centreOf(b)
    local rx, ry
    if rf then rx, ry = centreOf(rf) end
    if bx and rx then
        return bx - rx, by - ry, rel
    end
    return nil
end

-- UIParent-unit offsets as they're stored, or nil when the stored value is
-- out of bounds (a save validSaved would then drop on the next apply).
local function stored(unit, x, y)
    local k = storedUnit(unit, (Frames.AnchorOf(unit)))
    local sx, sy = x / k, y / k
    if not (sane(sx) and sane(sy)) then return nil end
    return sx, sy
end

-- Record a position without touching the frame (safe in combat): the one
-- owner of the saved format. x, y in UIParent units.
-- Set aside while the group layout places the frame (#132): refused.
function Frames.SavePosition(unit, x, y)
    if not (Frames.byUnit[unit] and sane(x) and sane(y)) or GlassUF.Link.Owns(unit) then return false end
    local sx, sy = stored(unit, x, y)
    if not sx then return false end
    Frames.db.pos[unit] = { "CENTER", (Frames.AnchorOf(unit)), "CENTER", sx, sy }
    return true
end

-- Place one frame at CENTER offsets from its leader (or the screen centre),
-- in UIParent units rounded to 0.5; saved unless `live` (the unlock-mode drag
-- in flight). Refused in combat: these are protected frames. Refused too when
-- the stored value would be out of bounds, before anything moves (#217).
-- Returns true and the (rounded) offsets it applied, in UIParent units.
function Frames.SetPosition(unit, x, y, live)
    local b = Frames.byUnit[unit]
    if not b or InCombatLockdown() or GlassUF.Link.Owns(unit) then return false end
    if not (sane(x) and sane(y)) then return false end
    x, y = math.floor(x * 2 + 0.5) / 2, math.floor(y * 2 + 0.5) / 2
    if not stored(unit, x, y) then return false end
    local _, rf = Frames.AnchorOf(unit)
    local s = Frames.ScaleOf(unit)
    GlassUF.Link.Snap(b)
    b:ClearAllPoints()
    -- SetPoint offsets are in the button's own units, on either anchor.
    b:SetPoint("CENTER", rf, "CENTER", x / s, y / s)
    if not live then
        Frames.SavePosition(unit, x, y)
        GlassUF.Link.Moved(unit)   -- a pet saved on the screen may ride the player now (#132)
    end
    return true, x, y
end

-- Rewrite older saves in the current form, measured from the live rects (out
-- of combat, when the frames are laid out; unlock mode runs it first). Never
-- a save the group layout set aside (#132), nor a follower saved on the
-- screen while its leader is linked: measured against the linked leader, it
-- would come back somewhere else.
function Frames.NormalizeSaves()
    if InCombatLockdown() then return end
    local Link = GlassUF.Link
    for _, unit in ipairs(Frames.ORDER) do
        local p = validSaved(unit)
        local aside = Link.Owns(unit) or (p and p[2] == "UIParent" and Link.Carried(unit))
        if p and not aside and not canonical(unit, p) then
            local x, y = Frames.PositionOf(unit)
            if x then Frames.SetPosition(unit, x, y) end
        end
    end
end

-- One frame back to its default (and, for a leader, its followers with it).
function Frames.ResetPosition(unit)
    local b = Frames.byUnit[unit]
    if not b or InCombatLockdown() or GlassUF.Link.Owns(unit) then return false end
    Frames.db.pos[unit] = nil
    applyPosition(b)
    GlassUF.Link.Moved(unit)
    return true
end

-- Every frame back to its default, but a save the group layout set aside (#132).
function Frames.ResetPositions()
    local kept = {}
    for unit, p in pairs(Frames.db.pos) do
        if GlassUF.Link.Owns(unit) then kept[unit] = p end
    end
    Frames.db.pos = kept
    -- Leaders first (ORDER), so followers anchor to their final spot.
    for _, unit in ipairs(Frames.ORDER) do
        local b = Frames.byUnit[unit]
        if b then applyPosition(b) end
    end
    GlassUF.Link.Moved("pet")
end

-- Apply a group's requested scale (#217): out of combat. Any drag in flight
-- ends first, with the old scale that describes it; then every button of the
-- group scales and is re-placed (leaders first), the bars on those buttons
-- are re-placed (a detached one keeps its screen spot, see Castbar.PlaceAt),
-- and the layout is announced once (GlassActionBars follows the player and
-- pet rects; ThreatView re-docks on it).
local function applyScale(group)
    Frames.scaleQueued[group] = nil
    GlassUF.Movers.FinishDrag()
    local s = Frames.scaleReq[group] or 1
    Frames.scaleApplied[group] = s
    local placed = {}
    for _, unit in ipairs(Frames.ORDER) do
        local b = Frames.byUnit[unit]
        if b and Frames.GroupOf(unit) == group then
            b:SetScale(s)
            placed[#placed + 1] = b
        end
    end
    for _, b in ipairs(placed) do
        applyPosition(b)
        -- A 3D model's camera isn't redone when its parent's scale changes:
        -- it stayed zoomed for the old size (seen in game, #219). A portrait
        -- paint loads it afresh.
        if b.tile then Engine.MarkDirty(b, "portrait") end
    end
    local Castbar = GlassUF.Castbar
    for _, c in pairs(Castbar.bars) do
        if c.b and c.b.unit and Frames.GroupOf(c.b.unit) == group then Castbar.Place(c) end
    end
    GlassUF.Movers.Refresh()
    GlassUF.Link.Announce()
end

-- Set a group's scale ("player" or "target"): applied now, or when combat
-- ends (the last request wins, one message per wait). Returns ok, "combat"
-- when it waits, and the scale taken.
Frames.scaleQueued = {}
function Frames.SetScale(group, s)
    if not Frames.scaleReq[group] then return false end
    s = Frames.NormalizeScale(s)
    if not s then return false end
    Frames.scaleReq[group] = s
    if InCombatLockdown() then
        local first = not Frames.scaleQueued[group]
        Frames.scaleQueued[group] = true
        GlassUF.WhenOutOfCombat("scale:" .. group, function() applyScale(group) end,
            first and "the frames resize when combat ends" or false)
        return true, "combat", s
    end
    applyScale(group)
    return true, nil, s
end

-- Resting "zzz": Blizzard's own animated PlayerFrame flipbook when the client
-- has the atlas (a 6x7 sheet, 42 frames in 1.5 s, as Blizzard's PlayerFrame.xml
-- plays it; SetAtlas, not SetTexture, or the sheet's padding slices into the
-- frames), else the classic static state icon SUF uses. Sits on the portrait
-- tile's top-left corner; the animation only runs while it is shown.
local REST_ATLAS = "UI-HUD-UnitFrame-Player-Rest-Flipbook"
local function hasAtlas(name)
    local ct = rawget(_G, "C_Texture")
    local fn = ct and ct.GetAtlasExists
    if not fn then return false end
    local ok, yes = pcall(fn, name)
    return ok and yes == true
end

local function buildResting(top, large)
    local holder = CreateFrame("Frame", nil, top)
    holder:SetFrameLevel(top:GetFrameLevel() + 1)
    local s = large and 22 or 16
    holder:SetSize(s, s)
    -- Tucked into the corner so it reads as attached to the portrait (the
    -- flipbook's Zs rise up and right from the bottom-left of its cell).
    holder:SetPoint("CENTER", top, "TOPLEFT", s * 0.5, -s * 0.6)
    local tex = holder:CreateTexture(nil, "OVERLAY", nil, 7)
    if hasAtlas(REST_ATLAS) then
        tex:SetAtlas(REST_ATLAS)
        tex:SetSize(s, s * 21 / 16)   -- one flipbook cell is 16x21
        tex:SetPoint("CENTER", holder, "CENTER", 0, 0)
        local anim = holder:CreateAnimationGroup()
        anim:SetLooping("REPEAT")
        local flip = anim:CreateAnimation("FlipBook")
        flip:SetTarget(tex)
        flip:SetDuration(1.5)
        flip:SetFlipBookRows(7)
        flip:SetFlipBookColumns(6)
        flip:SetFlipBookFrames(42)
        flip:SetFlipBookFrameWidth(0)
        flip:SetFlipBookFrameHeight(0)
        holder:SetScript("OnShow", function() anim:Play() end)
        holder:SetScript("OnHide", function() anim:Stop() end)
        holder.animated = true
    else
        tex:SetTexture("Interface\\CharacterFrame\\UI-StateIcon")
        tex:SetTexCoord(0, 0.5, 0, 0.421875)
        tex:SetAllPoints(holder)
    end
    holder:Hide()
    return holder
end

-- Indicator icons on the glass top layer (above the rim). Raid target sits on
-- the top edge, leader and loot on the top-left corner, PvP on the portrait.
local function buildIndicators(b, body, g, L, tileGlass)
    local want = L.indicators
    if not want then return end
    local large = L.size == "large"
    local ind = {}
    local function icon(size)
        local t = g.top:CreateTexture(nil, "OVERLAY", nil, 7)
        t:SetSize(size, size)
        t:Hide()
        return t
    end
    if want.raidTarget then
        ind.raidTarget = icon(large and 20 or 14)
        ind.raidTarget:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
        b.indicators = ind   -- placeMark reads it
        placeMark(b)
    end
    local cornerX = large and 14 or 9   -- the top-left corner slot
    b.indCorner = { anchor = body, x = cornerX }
    if want.leader then
        ind.leader = icon(large and 14 or 11)
        ind.leader:SetPoint("CENTER", body, "TOPLEFT", cornerX, 0)
    end
    if want.masterLoot then
        ind.masterLoot = icon(large and 12 or 10)
        ind.masterLoot:SetTexture("Interface\\GroupFrame\\UI-Group-MasterLooter")
        ind.masterLoot:SetPoint("CENTER", body, "TOPLEFT", cornerX, 0)
    end
    -- PvP badge on the portrait tile's own top layer, inset so it stays on the
    -- tile, in the corner away from the body (mirrored for a right-side portrait).
    if want.pvp and tileGlass then
        local s = large and 24 or 18
        local left = L.portrait == "left"
        ind.pvp = tileGlass.top:CreateTexture(nil, "OVERLAY", nil, 7)
        ind.pvp:SetSize(s, s)
        ind.pvp:SetPoint("CENTER", tileGlass.top, left and "BOTTOMLEFT" or "BOTTOMRIGHT",
            left and s / 2 or -s / 2, s / 2)
        ind.pvp:Hide()
    end
    if want.resting and tileGlass then ind.resting = buildResting(tileGlass.top, large) end
    -- Hunter pet happiness: its own square, nearly as tall as the frame,
    -- placed by placeHappiness (left of the portrait by default). No glass
    -- tile: the texture has its own border, and sliced masks break on tiles
    -- this small (LibGlass docs/GLASS-MATERIAL.md §6).
    if want.happiness then
        local s = L.h - 6
        ind.happiness = g.top:CreateTexture(nil, "OVERLAY", nil, 7)
        ind.happiness:SetSize(s, s)
        ind.happiness:SetTexture("Interface\\PetPaperDollFrame\\UI-PetHappiness")
        ind.happiness:Hide()
    end
    b.indicators = ind
end

-- A translucent bar over a glass bar's fill (`base`: the health bar, or the
-- player's cast bar for the latency block), with the base's FULL geometry, in
-- a clip frame at base level + `level` (over the glass track at +1, under the
-- glass overlay at +4).
-- `fromEdge` clips it to the part past the health fill's moving edge. No Lua
-- geometry from secrets: the client moves the fill edge, the clip follows.
local function overlayBar(base, color, level, fromEdge)
    local clip = CreateFrame("Frame", nil, base)
    if fromEdge then
        clip:SetPoint("TOPLEFT", base:GetStatusBarTexture(), "TOPRIGHT", 0, 0)
        clip:SetPoint("BOTTOMRIGHT", base, "BOTTOMRIGHT", 0, 0)
    else
        clip:SetAllPoints(base)
    end
    clip:SetClipsChildren(true)
    clip:SetFrameLevel(base:GetFrameLevel() + level)
    local bar = CreateFrame("StatusBar", nil, clip)
    bar:SetFrameLevel(clip:GetFrameLevel())   -- a child would default to +1, tying the overlay
    bar:SetStatusBarTexture(Glass.MEDIA .. "bar_fill")
    bar:SetStatusBarColor(color[1], color[2], color[3])
    bar:SetAlpha(color[4])
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    -- The rounded mask covers the base bar's bounds, so only the far end
    -- is rounded, never the seam against the fill.
    bar:GetStatusBarTexture():AddMaskTexture(Glass.Mask(bar, "bar_mask", 8, 0, base))
    return bar
end
Frames.OverlayBar = overlayBar   -- the cast bar's latency block (Castbar.lua) too

-- Incoming heals (#13): the FULL health-bar width, anchored to the health
-- fill's moving edge and clipped at the bar's boundary, so a heal of X% of
-- max always reads as X% (a bar squeezed into the remaining gap would
-- understate it). Level +3: above the health-loss bar.
local HEAL_COLOR = { 0.35, 0.95, 0.55, 0.45 }
local function buildHealPrediction(b)
    local calc = API.NewHealCalculator()
    if not calc then return end
    local pred = overlayBar(b.health, HEAL_COLOR, 3, false)
    pred:SetSize(b.healthWidth, b.health:GetHeight())
    pred:SetPoint("TOPLEFT", b.health:GetStatusBarTexture(), "TOPRIGHT", 0, 0)
    b.healCalc, b.healPred = calc, pred
end

-- Absorb shields left (#171): a segment PAST the health fill (owner's pick,
-- Blizzard's layout), the full health-bar width, so a shield of X% of max
-- reads as X% of the bar. It starts where the incoming heals end: anchored to
-- the heal prediction's own fill edge (to the health fill's when there's no
-- prediction bar), so the client chains them with no Lua geometry from
-- secrets. Clipped at the bar's end: near full health only the missing part
-- shows. Its colour is the health colour's darker shade (healthColor); this
-- grey is only until the first paint, the alpha is kept.
local ABSORB_COLOR = { 0.50, 0.50, 0.50, 0.90 }
local function buildAbsorb(b)
    if not API.HasAbsorbs() then return end
    local bar = overlayBar(b.health, ABSORB_COLOR, 3, false)
    bar:SetSize(b.healthWidth, b.health:GetHeight())
    local edge = (b.healPred or b.health):GetStatusBarTexture()
    bar:SetPoint("TOPLEFT", edge, "TOPRIGHT", 0, 0)
    b.absorbBar = bar
    b.channels.absorb = true
end

-- Combo points: five glossy pips on the target body's top edge, right half,
-- over dim slots (0 points reads as five empty slots). No sliced masks: they
-- break on tiles this small.
local COMBO_COLOR = { 1.00, 0.82, 0.20 }
local function buildCombo(b, body, g)
    local holder = CreateFrame("Frame", nil, g.top)
    holder:SetSize(5 * 12 + 4 * 3, 8)
    holder:SetPoint("CENTER", body, "TOP", 90, 0)
    holder:SetFrameLevel(g.top:GetFrameLevel() + 1)
    local pips = {}
    for i = 1, 5 do
        local slot = holder:CreateTexture(nil, "ARTWORK")
        slot:SetSize(12, 8)
        slot:SetPoint("LEFT", holder, "LEFT", (i - 1) * 15, 0)
        slot:SetColorTexture(0, 0, 0, 0.55)
        local pip = holder:CreateTexture(nil, "OVERLAY")
        pip:SetAllPoints(slot)
        pip:SetTexture(Glass.MEDIA .. "bar_fill")
        pip:SetVertexColor(COMBO_COLOR[1], COMBO_COLOR[2], COMBO_COLOR[3], 1)
        pip:SetAlpha(0)
        pips[i] = pip
    end
    holder:Hide()
    b.combo = { holder = holder, pips = pips, class = playerClass() }
    b.channels.combo = true
end

-- Druid mana while in a form (bear rage, cat energy): a thin glass strip just
-- under the player frame (druids have no pet; the strip follows the body).
local function buildDruidMana(b, body, L)
    local host = CreateFrame("Frame", nil, b)
    host:SetSize(L.w, 16)
    host:SetPoint("TOP", body, "BOTTOM", 0, -3)
    host:SetFrameLevel(b:GetFrameLevel() + 1)
    Glass.Apply(host, "small")
    local inset = Glass.Inset("small")
    local bar = Glass.Bar(host, 16 - 2 * inset)
    quietTrack(bar)
    bar:SetPoint("TOPLEFT", host, "TOPLEFT", inset, -inset)
    bar:SetPoint("TOPRIGHT", host, "TOPRIGHT", -inset, -inset)
    bar:SetFrameLevel(Glass.ContentLevel(host))
    bar:SetStatusBarColor(POWER_COLORS.MANA[1], POWER_COLORS.MANA[2], POWER_COLORS.MANA[3])
    host:Hide()
    b.druidMana = { host = host, bar = bar, width = L.w - 2 * inset }   -- the bar's width (#118)
    b.channels.druidmana = true
end

-- Health loss (#40): the health bar's own geometry, clipped from the fill
-- edge. A light red, so it still reads next to a hostile (red) health fill.
local LOSS_COLOR = { 1.00, 0.55, 0.50, 0.90 }
local function buildHealthLoss(b)
    local loss = overlayBar(b.health, LOSS_COLOR, 2, true)
    loss:SetAllPoints(b.health)
    b.lossBar = loss
end

-- The hover tooltip (#80): Blizzard's own unit tooltip (UnitFrame_OnEnter
-- reads self.unit, anchors it the default way and keeps it updated), as SUF
-- and DinoUF do on Forever. Never on a forbidden tooltip; both looked up when
-- used, and an error there never reaches the button.
local function tooltipEnter(self)
    local tt, fn = rawget(_G, "GameTooltip"), rawget(_G, "UnitFrame_OnEnter")
    if not (tt and fn) or tt:IsForbidden() then return end
    local ok, err = pcall(fn, self)
    if not ok then API.Fail("tooltip", err) end
end
local function tooltipLeave(self)
    local tt, fn = rawget(_G, "GameTooltip"), rawget(_G, "UnitFrame_OnLeave")
    if not (tt and fn) or tt:IsForbidden() then return end
    pcall(fn, self)
end

-- The rows inside a body with a cast row (the player's): health, power, the
-- docked cast row, the docked swing rows (#87). One owner: Castbar and Swing
-- set b.castShown / b.swingCount and call this; every height and anchor is
-- derived from both on every call. Health gives the room, never under
-- HEALTH_MIN; below that, power gives the rest, down to POWER_MIN. Nothing
-- here is protected (the body is a mouse-less child): it works in combat.
Frames.SWING_ROW, Frames.SWING_GAP = 3, 1
local HEALTH_MIN, POWER_MIN = 12, 6

function Frames.RowHeights(b)
    local r = b.castShown and b.rows.casting or b.rows.idle
    local health = r.health - (b.swingCount or 0) * (Frames.SWING_ROW + Frames.SWING_GAP)
    local power = r.power
    if health < HEALTH_MIN then
        power = math.max(POWER_MIN, power - (HEALTH_MIN - health))
        health = HEALTH_MIN
    end
    return health, r.gap, power
end

function Frames.ReflowRows(b)
    if not b.rows then return end
    local health, gap, power = Frames.RowHeights(b)
    b.health:SetHeight(health)
    if b.healPred then b.healPred:SetHeight(health) end
    if b.absorbBar then b.absorbBar:SetHeight(health) end
    b.power:ClearAllPoints()
    b.power:SetPoint("TOPLEFT", b.health, "BOTTOMLEFT", 0, -gap)
    b.power:SetPoint("TOPRIGHT", b.health, "BOTTOMRIGHT", 0, -gap)
    b.power:SetHeight(power)
    -- The swing rows go under the docked cast row while it shows, else under power.
    if b.swingDock then
        local above = (b.castShown and b.cast and b.cast.bar) or b.power
        b.swingDock:ClearAllPoints()
        b.swingDock:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -Frames.SWING_GAP)
        b.swingDock:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, -Frames.SWING_GAP)
    end
end

-- Portraits (#97): "3d" (the model, 2D when it has none), "2d" (always the
-- client's 2D portrait: cheaper, the same look on every unit) or "none" (no
-- tile; the button narrows to the body). Frames.portraitReq[unit] is what
-- was asked (saved); b.portraitMode what is applied. 3D <-> 2D applies live,
-- in combat too (nothing protected); anything to or from "none" resizes the
-- secure button, so in combat it waits (the last request wins).
Frames.PORTRAIT_MODES = { ["3d"] = true, ["2d"] = true, none = true }
Frames.portraitReq = {}

function Frames.PortraitModeOf(unit)
    return Frames.portraitReq[unit] or "3d"
end

-- The tile's indicators (PvP, resting) live on the tile; with no tile, on the
-- body's top glass layer, the same corner.
local function placeTileIndicators(b)
    local ind, L = b.indicators, b.layout
    if not ind then return end
    local onTile = b.portraitMode ~= "none"
    local top = onTile and b.tileTop or b.glass.top
    local large, left = L.size == "large", L.portrait == "left"
    if ind.pvp then
        local s = large and 24 or 18
        ind.pvp:SetParent(top)
        ind.pvp:ClearAllPoints()
        ind.pvp:SetPoint("CENTER", top, left and "BOTTOMLEFT" or "BOTTOMRIGHT", left and s / 2 or -s / 2, s / 2)
    end
    if ind.resting then
        local s = large and 22 or 16
        ind.resting:SetParent(top)
        ind.resting:SetFrameLevel(top:GetFrameLevel() + 1)
        ind.resting:ClearAllPoints()
        ind.resting:SetPoint("CENTER", top, "TOPLEFT", s * 0.5, -s * 0.6)
    end
end

-- Apply a mode to a built frame. Out of combat whenever it changes "none"
-- (the button's size); the callers make sure.
local function applyPortrait(b, mode)
    local L = b.layout
    if not b.tile then return end
    local wasNone = b.portraitMode == "none"
    b.portraitMode = mode
    b.portraitToken = (b.portraitToken or 0) + 1   -- a pending 3D retry never lands after a switch
    local showTile = mode ~= "none"
    b.tile:SetShown(showTile)
    if (mode == "none") ~= wasNone then
        b:SetSize(L.w + (showTile and (L.h + GAP) or 0), L.h)
        GlassUF.Link.WidthChanged(b.unit)   -- it keeps its edge by the group layout's grid (#132)
    end
    if mode == "none" then
        b.model:ClearModel()
        b.model:Hide()
        b.portrait2D:Hide()
    end
    placeTileIndicators(b)
    placeLevel(b)
    placeHappiness(b)
    placeMark(b)
    GlassUF.Auras.PlaceCC(b)   -- over the tile, or where it would be (#159)
    GlassUF.DotView.Place(b)   -- the kill icon, the same (#175)
    if b.unit == "player" and GlassUF.Timer then GlassUF.Timer.Place() end   -- over the tile, or not (#120)
    Engine.MarkDirty(b, "portrait")
    Engine.MarkDirty(b, "name")
end

function Frames.SetPortraitMode(unit, mode)
    local b = Frames.byUnit[unit]
    if not (b and b.tile and Frames.PORTRAIT_MODES[mode]) then return false end
    Frames.portraitReq[unit] = mode ~= "3d" and mode or nil
    local resize = (mode == "none") ~= (b.portraitMode == "none")
    if resize and InCombatLockdown() then
        GlassUF.WhenOutOfCombat("portrait:" .. unit, function()
            applyPortrait(b, Frames.PortraitModeOf(unit))
        end, "the portrait changes when combat ends")
        return true, "combat"
    end
    applyPortrait(b, mode)
    return true
end

local function build(unit)
    local L = Frames.LAYOUT[unit]
    local size = L.size
    local tileW = L.portrait and (L.h + GAP) or 0

    local b = CreateFrame("Button", "GlassUF_" .. unit, UIParent, "SecureUnitButtonTemplate")
    b.unit, b.layout = unit, L
    local hasPower = L.power and not L.nameOnly   -- nameOnly: just the name over a health bar
    b.channels = { name = true, color = true, health = true, power = hasPower or nil,
                   happiness = (L.indicators and L.indicators.happiness) or nil,
                   indicators = L.indicators and true or nil,
                   heal = L.healPrediction or nil,
                   portrait = L.portrait and true or nil, cast = L.cast or nil }
    b:SetSize(L.w + tileW, L.h)
    b:SetAttribute("unit", unit)
    b:SetAttribute("*type1", "target")
    b:SetAttribute("*type2", "togglemenu")
    -- Clique's convention (#125): a click-caster (GlassRaidFrames, Clique) finds
    -- the button here. Read the table at registration time, never into a
    -- file-load local: the click-caster may have put a watching table in its place.
    local registry = rawget(_G, "ClickCastFrames")
    if type(registry) ~= "table" then
        registry = {}
        rawset(_G, "ClickCastFrames", registry)
    end
    registry[b] = true   -- a plain assignment: the click-caster's __newindex must see it
    b:RegisterForClicks(API.UnitButtonClicks())
    b:HookScript("OnEnter", tooltipEnter)
    b:HookScript("OnLeave", tooltipLeave)
    b:SetClampedToScreen(true)
    -- Its group's scale (#217) before its first place: the build itself may
    -- have waited for combat to end, so this is the one place it's set at load.
    local scale = Frames.ScaleOf(unit)
    if scale ~= 1 then b:SetScale(scale) end
    applyPosition(b)   -- leaders are built first (ORDER), so a follower's leader exists

    -- The glass hosts are plain children without mouse, so a click anywhere
    -- on the unit (portrait included) reaches the secure button.
    local body = CreateFrame("Frame", nil, b)
    body:SetSize(L.w, L.h)
    -- One point on the button: the group layout's glide offsets it (#132).
    b.bodyPoint = L.portrait == "left" and "RIGHT" or "LEFT"
    body:SetPoint(b.bodyPoint, b, b.bodyPoint)
    body:SetFrameLevel(b:GetFrameLevel() + 1)
    local g = Glass.Apply(body, size)
    b.glass, b.body = g, body

    local inset = Glass.Inset(size)
    local large = size == "large"
    local gap = large and 4 or 2
    local healthH = hasPower and (large and 34 or 17) or (L.h - 2 * inset)
    b.health = Glass.Bar(body, healthH)
    quietTrack(b.health)
    b.healthWidth = L.w - 2 * inset   -- the health bar's width (anchored inset on both sides)
    b.health:SetPoint("TOPLEFT", body, "TOPLEFT", inset, -inset)
    b.health:SetPoint("TOPRIGHT", body, "TOPRIGHT", -inset, -inset)
    b.health:SetFrameLevel(Glass.ContentLevel(body))
    if hasPower then
        b.power = Glass.Bar(body, L.h - 2 * inset - healthH - gap)
        quietTrack(b.power)
        b.power:SetPoint("TOPLEFT", b.health, "BOTTOMLEFT", 0, -gap)
        b.power:SetPoint("TOPRIGHT", b.health, "BOTTOMRIGHT", 0, -gap)
        b.power:SetFrameLevel(Glass.ContentLevel(body))
        local idle = { health = healthH, gap = gap, power = L.h - 2 * inset - healthH - gap }
        b.rows = { idle = idle, casting = GlassUF.Castbar.CastingRows(idle) }
    end

    local textSize = large and 15 or 11
    local pad = large and 9 or 5
    b.nameText = Glass.Font(g.top, textSize, "LEFT")
    b.namePad = pad
    if not L.nameOnly then
        b.valueText = Glass.Font(g.top, textSize, "RIGHT")
        b.valueText:SetPoint("RIGHT", b.health, "RIGHT", -pad, 0)
    end
    anchorName(b, false)
    if hasPower and large then
        b.powerText = Glass.Font(g.top, 11, "RIGHT")
        b.powerText:SetPoint("RIGHT", b.power, "RIGHT", -7, 0)
        -- Level (and classification) in its own string, so it stays when the
        -- power numbers beside it fade out on a unit with no power.
        if L.text and L.text.powerLevel then
            b.levelText = Glass.Font(g.top, 11, "LEFT")
            b.levelText:SetPoint("LEFT", b.power, "LEFT", 7, 0)
        end
        if L.text and L.text.powerLeft then
            b.powerLeftText = Glass.Font(g.top, 11, "LEFT")
            if b.levelText then
                b.powerLeftText:SetPoint("LEFT", b.levelText, "RIGHT", 6, 0)
            else
                b.powerLeftText:SetPoint("LEFT", b.power, "LEFT", 7, 0)
            end
            b.powerLeftText:SetPoint("RIGHT", b.powerText, "LEFT", -6, 0)
        end
    end
    -- What fades on a unit with no power (#27); the level text never does.
    if hasPower then b.powerRegions = { b.power, b.powerText, b.powerLeftText } end

    local tileGlass
    if L.portrait then
        local tile = CreateFrame("Frame", nil, b)
        tile:SetSize(L.h, L.h)
        b.tilePoint = L.portrait == "left" and "LEFT" or "RIGHT"
        tile:SetPoint(b.tilePoint, b, b.tilePoint)
        tile:SetFrameLevel(b:GetFrameLevel() + 1)
        tileGlass = Glass.Apply(tile, size)
        local m = CreateFrame("PlayerModel", nil, tile)
        local mi = Glass.Inset(size) - 1
        m:SetPoint("TOPLEFT", tile, "TOPLEFT", mi, -mi)
        m:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -mi, mi)
        m:SetFrameLevel(Glass.ContentLevel(tile))
        m:SetKeepModelOnHide(true)
        -- The 2D fallback (#82): on the tile itself, under the model's frame,
        -- shown only while the model is hidden.
        local flat = tile:CreateTexture(nil, "ARTWORK")
        flat:SetAllPoints(m)
        flat:Hide()
        b.portrait2D = flat
        b.tile, b.tileTop = tile, tileGlass.top
        if b.levelText then
            -- The level can sit on the portrait: on the tile's own top layer,
            -- so its rim never covers it.
            b.levelOnTile = Glass.Font(tileGlass.top, 11, "CENTER")
            b.levelOnTile:SetPoint("BOTTOM", tile, "BOTTOM", 0, Glass.Inset(size) + 1)
        end
        b.model = m
    end

    if L.cast then b.cast = GlassUF.Castbar.Build(b, body, L) end
    -- Optional features build under pcall: a client that refuses one (as an
    -- aura-container anchor once did in game) must not abort the frame's
    -- build before RegisterUnitWatch / Engine.Register below, nor the frames
    -- built after it.
    attempt("build indicators", buildIndicators, b, body, g, L, tileGlass)
    if L.healthLoss then attempt("build health loss", buildHealthLoss, b) end
    local class = playerClass()
    if L.combo and (class == "ROGUE" or class == "DRUID") then attempt("build combo", buildCombo, b, body, g) end
    if L.druidMana and class == "DRUID" then attempt("build druid mana", buildDruidMana, b, body, L) end
    if L.healPrediction then attempt("build heal prediction", buildHealPrediction, b) end
    if L.healPrediction then attempt("build absorbs", buildAbsorb, b) end
    if L.auras then attempt("build auras", GlassUF.Auras.Attach, b, body) end
    attempt("build cc", GlassUF.Auras.AttachCC, b)   -- target and focus, when on (#159)
    attempt("build dots", GlassUF.DotView.Attach, b)   -- target and focus (#175)
    if L.sheen then b.sheen = Glass.Sheen(g, body, L.w, L.h) end

    placeLevel(b)
    placeHappiness(b)   -- after the portrait tile exists
    placeMark(b)        -- a right-hand mark may step past the happiness icon
    -- The saved portrait mode (#97), at build: before any lockdown.
    if b.tile then
        b.portraitMode = "3d"
        local mode = Frames.PortraitModeOf(unit)
        if mode ~= "3d" then applyPortrait(b, mode) end
    end
    RegisterUnitWatch(b)
    Engine.Register(b, { ticker = L.ticker })
    Frames.byUnit[unit] = b
    return b
end

-- A new unit behind a token (target, focus, pet): its cast bar forgets the
-- old unit's cast state. A fresh target also sweeps the sheen across its
-- frame. Only the target: a focus change must not replay it or cut off the
-- target's cast flash.
Engine.OnTokenChanged = function(base)
    local f = Frames.byUnit[base]
    -- A per-token DoT key belongs to the old unit (#175; GUID keys stay).
    GlassUF.Dots.TokenChanged(base)
    -- The old unit's cast state is not the new one's; a preview's sample is its own (#109).
    if f and f.cast and not GlassUF.Preview.active then GlassUF.Castbar.TokenChanged(f.cast) end
    -- The crowd-control icon follows a new focus (#159); the target's below.
    if f and f.ccContainer and base == "focus" then GlassUF.Auras.Refresh(f) end
    if base ~= "target" then return end
    local t = f
    if t and (t.auraContainers or t.ccContainer) then GlassUF.Auras.Refresh(t) end
    if t and t.sheen and UnitExists("target") then
        t.sheen:Stop()
        t.sheen:Play()
    end
end

-- Called once at ADDON_LOADED, before any lockdown can apply.
function Frames.Build(db)
    Frames.db = db
    if Frames.MARK_POSITIONS[db.mark] then Frames.markPos = db.mark end
    if db.aggroRed == false then Frames.aggroRed = false end
    if db.absorbBar == false then Frames.absorbs = false end
    GlassUF.Castbar.Configure(db)
    GlassUF.Auras.ConfigureCC(db)
    GlassUF.DotView.Configure(db)
    GlassUF.Zoom.Configure(db)
    if Frames.LEVEL_POSITIONS[db.level] then Frames.levelPos = db.level end
    if Frames.HAPPINESS_POSITIONS[db.happiness] then Frames.happinessPos = db.happiness end
    if type(db.portrait) == "table" then
        for unit, mode in pairs(db.portrait) do
            if Frames.PORTRAIT_MODES[mode] and mode ~= "3d" then Frames.portraitReq[unit] = mode end
        end
    end
    if type(db.healthText) == "table" then
        for unit, kind in pairs(db.healthText) do
            if HEALTH_FORMAT_OK[kind] then Frames.healthFormat[unit] = kind end
        end
    end
    -- The group scales (#217): junk is 1.
    if type(db.frameScale) == "table" then
        for group in pairs(Frames.scaleReq) do
            local s = Frames.NormalizeScale(db.frameScale[group]) or 1
            Frames.scaleReq[group], Frames.scaleApplied[group] = s, s
        end
    end
    for _, unit in ipairs(Frames.ORDER) do build(unit) end
    -- The swing rows (#87): in the player's frame, after its cast bar.
    if Frames.byUnit.player then attempt("build swing", GlassUF.Swing.Build, Frames.byUnit.player, db) end
    -- The combat timer (#120): a pill over the player's portrait.
    if Frames.byUnit.player then attempt("build timer", GlassUF.Timer.Build, Frames.byUnit.player, db) end
    -- The totem icons (#224): over the player's frame, off by default.
    if Frames.byUnit.player then attempt("build totems", GlassUF.Totems.Build, Frames.byUnit.player, db) end
    -- The five-second rule (#94): on the player's mana bar and druid strip.
    if Frames.byUnit.player then attempt("build fsr", GlassUF.FiveSecond.Build, Frames.byUnit.player, db) end
    -- The mirror timers (#151): a detached pill of Castbar's.
    attempt("build mirror", GlassUF.Mirror.Build, db)
    -- The group layout (#132): GRF's state, once every frame and bar exists.
    GlassUF.Link.Built()
end
