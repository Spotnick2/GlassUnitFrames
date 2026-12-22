-- GlassUnitFrames.lua: bootstrap, saved settings, combat-deferred actions and
-- the /guf command.

local ADDON = ...
GlassUF = GlassUF or {}
local API, Glass, Frames, Blizzard = GlassUF.API, GlassUF.Glass, GlassUF.Frames, GlassUF.Blizzard
local say = API.Print

-- A help or usage line, whose "|" separate choices (#178): the client reads
-- a bare "|x" as an escape and drops it (on|off printed "onff"), so each is
-- doubled, which prints one. Only for lines without escape codes of their own.
local function usage(msg) say((msg:gsub("|", "||"))) end

-- Live material tweaks (Glass.TUNABLES): /guf <key> <value>, saved only
-- once set, so a new default in Glass.STYLE still reaches everyone who never
-- touched it.
-- The material knobs of the instance in use (Glass forwards to it, #102): read
-- when used, never kept from file load.
local function tweaks() return Glass.TUNABLES end
local function rangeText(t) return string.format("%g-%g", t.min, t.max) end

local DEFAULTS = { font = "arial", hideBlizzard = true, hideBlizzardCast = true }   -- #141: Blizzard's cast bar hidden

-- Read settings, fill missing keys. Nothing may REQUIRE a value to have
-- survived: SavedVariables were broken on builds before 70009.
local function ensureDefaults()
    if type(GlassUnitFramesDB) ~= "table" then GlassUnitFramesDB = {} end
    local db = GlassUnitFramesDB
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = v end
    end
    if type(db.pos) ~= "table" then db.pos = {} end
    if not Glass.FONTS[db.font] then db.font = DEFAULTS.font end
    -- Following Glass UI (#129): the saved knobs are kept, never applied or pruned.
    if GlassUF.following then return db end
    for _, t in ipairs(tweaks()) do
        if db[t.key] ~= nil and not t.set(db[t.key]) then db[t.key] = nil end
    end
    return db
end

-- Anything that touches the secure frames waits for combat to end. The queue
-- is ordered (a repeated key keeps its slot, newest function wins) and the
-- build always runs first: every other action assumes the frames exist.
local pending, order = {}, {}

-- message: text to print when deferred; nil = a default; false = silent.
local function whenOutOfCombat(key, fn, message)
    if InCombatLockdown() then
        if not pending[key] then order[#order + 1] = key end
        pending[key] = fn
        if message ~= false then say(message or "will do that when combat ends") end
        return
    end
    fn()
end
GlassUF.WhenOutOfCombat = whenOutOfCombat   -- the addon's one combat queue (Blizzard.lua uses it)

local function runPending()
    local run, keys = pending, order
    pending, order = {}, {}
    if run.build then run.build() end
    for _, key in ipairs(keys) do
        if key ~= "build" then run[key]() end
    end
end

--------------------------------------------------------------------------------
-- /guf secrets: which unit values come back secret, in or out of combat.
--------------------------------------------------------------------------------

local SECRET_PROBES = {
    { "hp",     function(u) return UnitHealth(u) end },
    { "hpMax",  function(u) return UnitHealthMax(u) end },
    { "hpPct",  function(u) return API.HealthPercent(u) end },
    { "hpAbbr", function(u) return AbbreviateNumbers(UnitHealth(u)) end },
    { "pw",     function(u) return UnitPower(u) end },
    { "pwMax",  function(u) return UnitPowerMax(u) end },
    { "pwType", function(u) return select(2, UnitPowerType(u)) end },
    { "name",   function(u) return GetUnitName(u, false) end },
    { "class",  function(u) return select(2, UnitClass(u)) end },
    { "react",  function(u) return UnitReaction(u, "player") end },
    { "dead",   function(u) return UnitIsDeadOrGhost(u) end },
    { "cast",   function(u) return (API.CastDuration(u)) end },
    { "mark",   function(u) return GetRaidTargetIndex(u) end },
    { "threat", function(u) return UnitThreatSituation("player", u) end, value = true },   -- #28: your threat on it
    { "combat", function(u) return UnitAffectingCombat(u) end },
    { "tgtMe",  function(u) return UnitIsUnit(u .. "target", "player") end },   -- #28: is it targeting you?
    { "pwAlpha", function(u) return API.PowerAlpha(u) end, value = true },   -- #27: the curve's opacity
}

local function classify(fn, u)
    local ok, v = pcall(fn, u)
    if not ok then return "ERR" end
    if API.IsSecret(v) then return "S" end
    if v == nil then return "nil" end
    return "ok"
end

local function secretsReport()
    say(string.format("secrets report, build %s, %s. S = secret, ok = plain, ERR = threw",
        API.ClientBuild(), InCombatLockdown() and "|cffff6060IN COMBAT|r" or "out of combat"))
    -- The hunter pet's happiness (1-3), once: C_PetInfo takes no unit.
    local ci = rawget(_G, "C_PetInfo")
    local okH, happy = pcall(function() return ci and ci.GetPetHappiness() end)
    say("  petHappiness=" .. ((not okH and "ERR") or (API.IsSecret(happy) and "S")
        or (happy == nil and "nil") or tostring(happy)))
    -- #29: the first combo pip's curve alpha (S = secret, 0/1 = plain), for rogues and druids.
    local okC, c1 = pcall(API.ComboAlpha, 1)
    say("  combo1=" .. ((not okC and "ERR") or (API.IsSecret(c1) and "S")
        or (c1 == nil and "nil") or tostring(c1)))
    -- The player's own threat state (as Blizzard's raid frames read it): once, not per frame.
    local okT, myThreat = pcall(UnitThreatSituation, "player")
    say("  myThreat=" .. ((not okT and "ERR") or (API.IsSecret(myThreat) and "S")
        or (myThreat == nil and "nil") or tostring(myThreat)))
    for _, u in ipairs(Frames.ORDER) do
        if UnitExists(u) then
            local parts = {}
            for _, p in ipairs(SECRET_PROBES) do
                local c = classify(p[2], u)
                -- A few probes are worth their plain value (0 or 1), not just "ok".
                if p.value and c == "ok" then
                    local ok, v = pcall(p[2], u)
                    if ok and type(v) == "number" then c = string.format("%.2f", v) end
                end
                parts[#parts + 1] = p[1] .. "=" .. c
            end
            -- What the raid-mark icon on this frame is actually doing.
            local f = Frames.byUnit[u]
            local icon = f and f.indicators and f.indicators.raidTarget
            if icon then parts[#parts + 1] = "markIcon=" .. (icon:IsShown() and "shown" or "hidden") end
            -- What the power bar's opacity ended up as (#27): 0.0 hidden, 1.0 shown.
            if f and f.power then
                local ok, a = pcall(f.power.GetAlpha, f.power)
                parts[#parts + 1] = "pwBar=" .. ((not ok and "ERR") or (API.IsSecret(a) and "S")
                    or string.format("%.1f", a))
            end
            say("  " .. u .. ": " .. table.concat(parts, " "))
        else
            say("  " .. u .. ": (no unit)")
        end
    end
    local any = false
    for step, err in pairs(GlassUF.paintFailures) do
        any = true
        say("  |cffff6060paint failed|r " .. step .. ": " .. err)
    end
    for _, e in ipairs(GlassUF.eventFailures) do
        any = true
        say("  |cffff6060event failed|r " .. e)
    end
    if not any then say("  no paint or event failures") end
end

--------------------------------------------------------------------------------
-- /guf totem: where Blizzard's TotemFrame lives on this client (#18). A
-- diagnostic only: hosting TotemFrame was removed in #58 (it's a managed
-- frame; moving it out of its container breaks Blizzard's layout code).
--------------------------------------------------------------------------------

-- Every client call guarded the same way: a report that throws prints nothing.
local function safe(f, method, ...)
    local fn = f and f[method]
    if type(fn) ~= "function" then return nil end
    return select(2, pcall(fn, f, ...))
end

local function frameName(f)
    if f == Blizzard.hiddenParent then return "GlassUF.hiddenParent" end
    return safe(f, "GetName") or ((safe(f, "GetObjectType") or "?") .. "(anonymous)")
end

-- Where a Blizzard frame lives: parent chain, first anchor, protection,
-- visibility. /guf totem is this for TotemFrame; /guf frame <Name> for
-- any global frame (names are case sensitive), e.g. PetActionBar.
local function frameReport(name, label)
    local tf = rawget(_G, name)
    if type(tf) ~= "table" then
        say(label .. ": no " .. name .. " global on this client")
        return
    end
    local chain, p, underHidden = {}, tf, false
    for _ = 1, 8 do
        local parent = safe(p, "GetParent")
        if not parent then break end
        if parent == Blizzard.hiddenParent then underHidden = true end
        chain[#chain + 1] = frameName(parent)
        p = parent
    end
    if #chain == 0 then chain[1] = "(none)"
    elseif safe(p, "GetParent") then chain[#chain + 1] = "..." end
    -- IsProtected returns (protected, explicitly): explicit means the frame
    -- itself is secure (reparenting it is combat-locked), implicit means only
    -- through its relationships.
    -- Every read of a client value inside pcall. A restricted frame can hand
    -- back secret offsets: they're checked before any formatting, since a
    -- caught touch is still a taint.log line on the client.
    local okP, prot, explicit = pcall(function() return tf:IsProtected() end)
    local okA, anchor = pcall(function()
        local point, anchorTo, relPoint, x, y = tf:GetPoint(1)
        if API.IsSecret(point) or API.IsSecret(anchorTo) or API.IsSecret(relPoint)
            or API.IsSecret(x) or API.IsSecret(y) then
            return "(unreadable anchor)"
        end
        if not point then return "(no anchor)" end
        return string.format("to %s (%s on %s, %s, %s)",
            (type(anchorTo) == "table") and frameName(anchorTo) or tostring(anchorTo or "screen"),
            tostring(point), tostring(relPoint), tostring(x), tostring(y))
    end)
    if not okA then anchor = "(unreadable anchor)" end
    local okC, n = pcall(function() return select("#", tf:GetChildren()) end)
    say(label .. ": " .. name .. " parent chain: " .. table.concat(chain, " > "))
    say(string.format("%s: anchored %s; points=%s; protected=%s explicitly=%s; shown=%s visible=%s; children=%s; under GlassUF's hidden parent=%s",
        label, anchor, tostring(safe(tf, "GetNumPoints")), tostring(okP and prot), tostring(okP and explicit),
        tostring(safe(tf, "IsShown")), tostring(safe(tf, "IsVisible")), tostring(okC and n or "?"), tostring(underHidden)))
end

local HELP = {
    "options  - open the options panel (Options > AddOns > Glass Unit Frames)",
    "font arial|friz  - text font (saved)",
    "look pearl|clean|classic  - the glass: LibGlass's Pearl (the default), Clean or Classic (after /reload, saved)",
    "timer on|off  - the combat timer over your portrait (saved)",
    "timer glow on|off  - a glow on it when a fight starts (saved)",
    "timer sound on|off|test  - a sound when a fight starts (saved; test plays it)",
    "flight on|off  - a taxi flight on your cast bar, from Glass Panel's flight timer (saved)",
    "breath on|off  - glass breath, fatigue and feign death bars (saved; Blizzard's follow after /reload)",
    "cc target|focus off|portrait|beside  - the crowd-control icon, over the portrait or beside the frame (saved)",
    "absorb on|off  - the absorb shields left (Power Word: Shield, ...) as a darker shade of the health colour past its fill (saved)",
    "dots on|off  - will your DoTs kill it: a marker on the target's and focus's health and a skull when lethal (saved)",
    "dots marker|ticks|icon|focus on|off  - one part of it (saved)",
    "regen on|off  - mana users: the next 2 s of regen past your mana bar's fill (saved)",
    "ramp whole|edge  - a bar's empty part: its colour fading across the whole bar, or just past the fill (saved)",
    "body clear|smoked  - the glass body: clear, or smoked (darker, after /reload, saved)",
    "level power|name|portrait  - where the target's level goes (saved)",
    "portrait player|target|pet 3d|2d|none  - a frame's portrait (saved; none waits for combat to end)",
    "happiness left|right|under  - hunter pet happiness: left of the pet's portrait, right of the frame, or under the portrait (saved)",
    "text <unit> curhp|curmaxhp|perhp|curmaxhp_perhp  - a frame's health text (saved)",
    "mark name|top|right  - raid mark before the name, on the top edge, or right of the frame (saved)",
    "mirror on|off  - unlock mode: moving the player or target frame mirrors the other (saved)",
    "snap grid|align on|off  - unlock mode: snap to the grid / align to other frames (saved)",
    "unlock | lock  - move frames: drag (the target carries its group, the player its pet), click to nudge x/y",
    "preview  - every frame and bar with sample data, on or off (out of combat; combat ends it)",
    "reset  - move frames back to the default layout (after combat if in combat)",
    "scale player|target 0.5-2  - the size of your frames (with the pet) or the target's (with ToT and focus) (saved; after combat if in combat)",
    "link on|off  - player and target beside Glass Raid Frames' centred layout, while it shows (saved)",
    "blizzard show|hide  - Blizzard's own frames for the units GlassUF draws (after /reload)",
    "secrets  - which unit values are secret right now, plus any paint failures",
    "threat on|off|always  - target threat; sound, expand, preview, reset, test",
    "totems on|off  - a shaman's totems and a hunter's hawks over your frame (saved)",
    "totem  - where Blizzard's totem bar lives (diagnostic)",
    "frame <Name>  - where any Blizzard frame lives, e.g. /guf frame PetActionBar",
}

-- Apply-and-save, one helper per setting: the slash commands and the options
-- panel both go through these, so saving can't drift between them.
local Settings_ = {}
GlassUF.Settings = Settings_

function Settings_.SetFont(key)
    if not Glass.SetFont(key) then return false end
    GlassUnitFramesDB.font = key
    return true
end

function Settings_.SetMark(pos)
    if not Frames.SetMarkPosition(pos) then return false end
    GlassUnitFramesDB.mark = pos
    return true
end

-- The glass look (#102, #129): Pearl the default (not saved), Clean or Classic saved.
-- Takes effect after /reload: LibGlass builds a look into each surface.
-- The glass body (#101): "smoked" saved, clear the default (not saved).
-- Takes effect after /reload, like the look.
-- While following Glass UI (#129), the look, body, ramp and knobs are set
-- there: every one of these refuses and writes nothing.
function Settings_.SetGlassBody(body)
    if GlassUF.following or not GlassUF.BODIES[body] then return false end
    GlassUnitFramesDB.glassBody = body ~= "clear" and body or nil
    return true
end

function Settings_.SetLook(look)
    if GlassUF.following or not GlassUF.LOOKS[look] then return false end
    GlassUnitFramesDB.look = look ~= GlassUF.DEFAULT_LOOK and look or nil
    return true
end

-- Where a bar's empty-part ramp lies (#117): across the whole bar (the
-- default, not saved) or from the fill's moving edge over RAMP_LENGTH of the
-- bar ("edge", saved). Live, on every bar. "edge" needs LibGlass r10's
-- SetTrackLength: with an older copy winning it's refused, but "whole" (what
-- that copy draws anyway) still clears a choice saved under r10.
GlassUF.RAMP_LENGTH = 0.05
GlassUF.RAMPS = { whole = true, edge = true }
function Settings_.SetTrackRamp(mode)
    if GlassUF.following or not GlassUF.RAMPS[mode] then return false end
    if Glass.SetTrackLength then
        if not Glass.SetTrackLength(mode == "edge" and GlassUF.RAMP_LENGTH or 0) then return false end
    elseif mode == "edge" then
        return false
    end
    GlassUnitFramesDB.trackRamp = mode == "edge" and "edge" or nil
    return true
end

-- A material knob (a Glass.TUNABLES entry), saved only once set.
function Settings_.SetTunable(t, v)
    if GlassUF.following or not t.set(v) then return false end
    GlassUnitFramesDB[t.key] = v
    return true
end

-- Every knob and the font back to the shipped defaults, saved values
-- forgotten so future default changes reach this player again.
function Settings_.ResetLook()
    if GlassUF.following then return false end
    for _, t in ipairs(Glass.TUNABLES) do
        t.set(t.default)
        GlassUnitFramesDB[t.key] = nil
    end
    Settings_.SetFont(DEFAULTS.font)
    Settings_.SetLook(GlassUF.DEFAULT_LOOK)   -- the glass look too (after /reload, #102)
    Settings_.SetGlassBody("clear")   -- and its body (#101)
    Settings_.SetTrackRamp("whole")   -- and the bars' ramp (#117)
    return true
end

-- Unlock mode (movers + nudge panel). Unlock is refused in combat, never queued.
function Settings_.Unlock()
    local ok, why = GlassUF.Movers.Unlock()
    if ok then
        say("frames unlocked: drag to move (the target carries its group), click to nudge. /guf lock when done")
    elseif why == "combat" then
        say("can't unlock frames in combat")
    end
    return ok
end

-- Preview mode (#109): every frame and bar with sample data. Refused in
-- combat; never saved. Returns whether it is on afterwards.
function Settings_.SetPreview(on)
    local P = GlassUF.Preview
    if on and not P.active then
        local ok, why = P.Start()
        if ok then
            say("preview on: every frame and bar shows sample data. /guf preview again to stop; combat stops it")
        elseif why == "combat" then
            say("can't preview in combat")
        end
    elseif not on and P.active then
        P.Stop()
        say("preview off")
    end
    GlassUF.Movers.SyncPreview()
    return P.active
end

-- Unlock-mode snapping ("snapGrid" / "snapAlign"), saved only when off.
function Settings_.SetSnap(key, on)
    if not GlassUF.Movers.SetSnap(key, on) then return false end
    if on then GlassUnitFramesDB[key] = nil else GlassUnitFramesDB[key] = false end
    return true
end

-- Mirror the player and target frames while moving them (saved only when off).
function Settings_.SetMirror(on)
    GlassUF.Movers.SetMirror(on)
    if on then GlassUnitFramesDB.mirror = nil else GlassUnitFramesDB.mirror = false end
end

function Settings_.Lock()
    GlassUF.Movers.Lock()
end

function Settings_.ResetPositions()
    whenOutOfCombat("reset", function()
        GlassUF.Movers.CancelDrag()   -- a drag in flight would re-save over the reset
        Frames.ResetPositions()
        GlassUF.Castbar.ResetPositions()   -- detached cast bars' spots and sizes (#74)
        GlassUF.Zoom.ResetSpots()          -- the combat zoom spots (the table being edited, #89)
        GlassUF.Movers.Refresh()      -- the open nudge panel shows the new numbers
        say(GlassUF.Link.Placing() and "positions reset (player and target stay with the group layout)"
            or "positions reset")
    end)
end

-- A frame group's scale (#217): "player" (with the pet) or "target" (with
-- ToT, ToTT, focus and focus target), 0.5-2. db.frameScale[group], saved only
-- when not 1, the table pruned when empty. Applied now, or when combat ends.
function Settings_.SetFrameScale(group, s)
    local ok, why, v = Frames.SetScale(group, s)
    if not ok then return false end
    local db = GlassUnitFramesDB
    if type(db.frameScale) ~= "table" then db.frameScale = {} end
    db.frameScale[group] = v ~= 1 and v or nil
    if next(db.frameScale) == nil then db.frameScale = nil end
    return true, why, v
end

-- The group layout's link (#132): player and target beside Glass Raid Frames'
-- centred layout. On by default; db.groupLink = false when off. Their own
-- positions come back exactly when it lets go.
function Settings_.SetGroupLink(on)
    GlassUF.Link.SetEnabled(on)
    if on then GlassUnitFramesDB.groupLink = nil else GlassUnitFramesDB.groupLink = false end
    if GlassUF.ReportSuite then GlassUF.ReportSuite() end
    return true
end

function Settings_.SetHealthFormat(unit, kind)
    if not Frames.SetHealthFormat(unit, kind) then return false end
    GlassUnitFramesDB.healthText = GlassUnitFramesDB.healthText or {}
    GlassUnitFramesDB.healthText[unit] = kind
    return true
end

-- A frame's portrait (#97): "3d" (default, not saved), "2d" or "none" in
-- db.portrait[unit]. To or from "none" waits for combat to end.
function Settings_.SetPortraitMode(unit, mode)
    local ok, why = Frames.SetPortraitMode(unit, mode)
    if not ok then return false end
    GlassUnitFramesDB.portrait = GlassUnitFramesDB.portrait or {}
    GlassUnitFramesDB.portrait[unit] = mode ~= "3d" and mode or nil
    if next(GlassUnitFramesDB.portrait) == nil then GlassUnitFramesDB.portrait = nil end
    return true, why
end

-- The crowd-control icon (#159), per unit: db.ccIcon[unit] = "portrait" |
-- "beside"; off is not saved, and an empty table goes. Applied out of combat.
function Settings_.SetCCIcon(unit, mode)
    if not GlassUF.Auras.SetCCMode(unit, mode) then return false end
    local db = GlassUnitFramesDB
    db.ccIcon = type(db.ccIcon) == "table" and db.ccIcon or {}
    db.ccIcon[unit] = mode ~= "off" and mode or nil
    if next(db.ccIcon) == nil then db.ccIcon = nil end
    return true
end

function Settings_.SetHappinessPosition(pos)
    if not Frames.SetHappinessPosition(pos) then return false end
    GlassUnitFramesDB.happiness = pos
    return true
end

function Settings_.SetLevelPosition(pos)
    if not Frames.SetLevelPosition(pos) then return false end
    GlassUnitFramesDB.level = pos
    return true
end

function Settings_.SetAggroRed(on)
    Frames.SetAggroRed(on)
    -- Saved only when turned off (the default is on). Not `(not on) and false
    -- or nil`: `false or nil` is nil, so "off" would never be saved.
    if on then GlassUnitFramesDB.aggroRed = nil else GlassUnitFramesDB.aggroRed = false end
end

-- Will my DoTs kill it? (#175): db.dots[key] = false when off, the table
-- pruned when empty. key: marker, ticks, icon, focus.
function Settings_.SetDots(key, on)
    if not GlassUF.DotView.SetOption(key, on) then return false end
    local db = GlassUnitFramesDB
    if on then
        if type(db.dots) == "table" then
            db.dots[key] = nil
            if next(db.dots) == nil then db.dots = nil end
        end
    else
        if type(db.dots) ~= "table" then db.dots = {} end
        db.dots[key] = false
    end
    return true
end

-- Absorb shields on the health bars (#171): db.absorbBar = false when off.
function Settings_.SetAbsorbs(on)
    Frames.SetAbsorbs(on)
    if on then GlassUnitFramesDB.absorbBar = nil else GlassUnitFramesDB.absorbBar = false end
    return true
end

-- Detach a cast bar from its frame (or attach it back), #74: saved in
-- db.castBars[unit].detached. Allowed in combat (the cast hosts are never
-- protected); while unlocked, its mover appears or goes.
function Settings_.SetCastDetached(unit, on)
    if not GlassUF.Castbar.SetDetached(unit, on) then return false end
    GlassUF.Movers.SyncBars()
    return true
end

-- A cast bar's scale (#74), shown while it's detached; saved in
-- db.castBars[unit].scale. Out of unlock mode too.
function Settings_.SetCastScale(unit, s)
    local ok = GlassUF.Castbar.SetScale(unit, s)
    if ok then GlassUF.Movers.Refresh() end
    return ok
end

-- A cast bar's detached size (#78): w or h may be nil (that one unchanged).
function Settings_.SetCastSize(unit, w, h)
    local ok = GlassUF.Castbar.SetSize(unit, w, h)
    if ok then GlassUF.Movers.Refresh() end
    return ok
end

-- Combat zoom (#89), per bar ("player", "target", "focus", "pet", "swing"):
-- saved in db.zoom[global|role][bar]; while unlocked, its spot's mover follows.
function Settings_.SetZoom(bar, on)
    if not GlassUF.Zoom.SetEnabled(bar, on) then return false end
    GlassUF.Movers.SyncBars()
    return true
end
function Settings_.SetZoomScale(bar, s)
    local ok, v = GlassUF.Zoom.SetScale(bar, s)
    GlassUF.Movers.Refresh()   -- an open nudge panel shows the new scale
    return ok, v
end
-- This character's role for the zoom (nil = global), saved per GUID.
function Settings_.SetZoomRole(role)
    if not GlassUF.Zoom.SetRole(role) then return false end
    GlassUF.Movers.SyncBars()
    GlassUF.Movers.Refresh()   -- the role's spot and scale in an open nudge panel
    GlassUF.Threat.Refresh()
    return true
end

function Settings_.SetThreatMode(mode) return GlassUF.Threat.SetMode(mode) end
function Settings_.SetThreatSound(on) return GlassUF.Threat.SetSound(on) end
function Settings_.SetThreatSoundNeedsTank(on) return GlassUF.Threat.SetSoundNeedsTank(on) end
function Settings_.SetThreatExpand(on) return GlassUF.Threat.SetExpand(on) end

-- The glass swing timer rows (#87): db.swingTimer = false when off.
function Settings_.SetSwingTimer(on)
    if not GlassUF.Swing.SetEnabled(on) then return false end
    if on then GlassUnitFramesDB.swingTimer = nil else GlassUnitFramesDB.swingTimer = false end
    return true
end

-- The combat timer (#120): db.combatTimer = false when off.
function Settings_.SetCombatTimer(on)
    if not GlassUF.Timer.SetEnabled(on) then return false end
    if on then GlassUnitFramesDB.combatTimer = nil else GlassUnitFramesDB.combatTimer = false end
    return true
end

-- Its alert at a fight's start (#186): the glow (db.timerGlow = false when
-- off) and the sound (db.timerSound = true when on).
function Settings_.SetTimerGlow(on)
    GlassUF.Timer.SetGlow(on)
    if on then GlassUnitFramesDB.timerGlow = nil else GlassUnitFramesDB.timerGlow = false end
    return true
end

function Settings_.SetTimerSound(on)
    GlassUF.Timer.SetSound(on)
    GlassUnitFramesDB.timerSound = on and true or nil
    return true
end

-- The flight on the player's cast bar (#148): db.flightBar = false when off.
function Settings_.SetFlightBar(on)
    if not GlassUF.Flight.SetEnabled(on) then return false end
    if on then GlassUnitFramesDB.flightBar = nil else GlassUnitFramesDB.flightBar = false end
    return true
end

-- The totem icons (#224): db.totems = true when on (off by default).
function Settings_.SetTotems(on)
    if not GlassUF.Totems.SetEnabled(on) then return false end
    GlassUnitFramesDB.totems = on and true or nil
    return true
end

-- The mirror timers (#151): db.mirrorTimers = false when off. Ours turn on and
-- off live; Blizzard's are hidden at load only while ours are on, so they
-- come back (or go) after a /reload.
function Settings_.SetMirrorTimers(on)
    if not GlassUF.Castbar.bars.mirror then return false end
    GlassUF.Mirror.SetEnabled(on)
    if on then GlassUnitFramesDB.mirrorTimers = nil else GlassUnitFramesDB.mirrorTimers = false end
    return true
end

-- The five-second rule strip (#94): db.fiveSecondRule = false when off,
-- db.fsrCombatOnly = false to show it out of combat too.
function Settings_.SetFiveSecond(on)
    GlassUF.FiveSecond.SetEnabled(on)
    if on then GlassUnitFramesDB.fiveSecondRule = nil else GlassUnitFramesDB.fiveSecondRule = false end
    return true
end
function Settings_.SetFiveSecondCombatOnly(on)
    GlassUF.FiveSecond.SetCombatOnly(on)
    if on then GlassUnitFramesDB.fsrCombatOnly = nil else GlassUnitFramesDB.fsrCombatOnly = false end
    return true
end

-- The regen segment (#118): db.manaRegen = false when off. Mana users only.
function Settings_.SetManaRegen(on)
    if not GlassUF.FiveSecond.SetRegen(on) then return false end
    if on then GlassUnitFramesDB.manaRegen = nil else GlassUnitFramesDB.manaRegen = false end
    return true
end

-- Blizzard's own swing bars: its "Enable Swing Timer" option (the
-- showSwingTimer CVar). Only ever from a click, out of combat.
function Settings_.SetBlizzardSwing(on) return GlassUF.Swing.SetBlizzardShown(on) end

-- A cast bar's spell icon: "left", "right" or "none" (saved only when not its default).
function Settings_.SetCastIcon(unit, side) return GlassUF.Castbar.SetIconSide(unit, side) end

-- The cast bars' colours (db.castColors[key] = { r, g, b, a }); nil r = default.
function Settings_.SetCastColor(key, r, g, b, a) return GlassUF.Castbar.SetColor(key, r, g, b, a) end
function Settings_.ResetCastColors() GlassUF.Castbar.ResetColors() end

-- Cast time precision, 0..3 decimals (db.castPrecision, saved only when not 1).
function Settings_.SetCastPrecision(p) return GlassUF.Castbar.SetPrecision(p) end

-- A detached cast bar in the exact horizontal middle of the screen.
function Settings_.CenterCast(unit)
    local ok = GlassUF.Castbar.CenterX(unit)
    if ok then GlassUF.Movers.Refresh() end
    return ok
end

-- The player cast bar's extras (#72): "latency" (the block), "latencyText"
-- (its ms figure, on a detached bar) and "pushback" (the +0.4 before the
-- time). Saved only when off.
function Settings_.SetCastOption(key, on)
    local Castbar = GlassUF.Castbar
    if not Castbar.SetOption(key, on) then return false end
    local dbKey = Castbar.DB_KEYS[key]
    if on then GlassUnitFramesDB[dbKey] = nil else GlassUnitFramesDB[dbKey] = false end
    return true
end

-- "show" brings back everything GlassUF hides from Blizzard, the cast bar too.
function Settings_.SetHideBlizzard(hide)
    GlassUnitFramesDB.hideBlizzard = hide and true or false
    if not hide then GlassUnitFramesDB.hideBlizzardCast = false end
end

local function tweakByKey(key)
    for _, t in ipairs(tweaks()) do if t.key == key then return t end end
end

local function slash(msg)
    local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    local rawArg = arg
    cmd, arg = cmd:lower(), arg:lower()
    if cmd == "font" then
        if Settings_.SetFont(arg) then
            say("font " .. arg)
        else
            usage("font arial|friz")
        end
    elseif cmd == "options" or cmd == "config" then
        if not (GlassUF.Options and GlassUF.Options.Open()) then
            say("options are in Game Menu > Options > AddOns > Glass Unit Frames")
        end
    elseif cmd == "happiness" then
        if Settings_.SetHappinessPosition(arg) then
            say("pet happiness " .. arg)
        else
            usage("happiness left|right|under (now " .. Frames.happinessPos .. ")")
        end
    elseif cmd == "level" then
        if Settings_.SetLevelPosition(arg) then
            say("level " .. arg)
        else
            usage("level power|name|portrait (now " .. Frames.levelPos .. ")")
        end
    elseif cmd == "text" then
        local unit, kind = arg:match("^(%S+)%s+(%S+)$")
        if unit and Settings_.SetHealthFormat(unit, kind) then
            say(unit .. " health text " .. kind)
        else
            usage("text <unit> " .. table.concat(Frames.HEALTH_FORMATS, "|") .. "  (e.g. /guf text target curmaxhp)")
        end
    elseif cmd == "portrait" then
        local unit, mode = arg:match("^(%S+)%s+(%S+)$")
        if unit and Settings_.SetPortraitMode(unit, mode) then
            say(unit .. " portrait " .. mode)
        else
            usage("portrait player|target|pet 3d|2d|none")
        end
    elseif cmd == "cc" then
        local unit, mode = arg:match("^(%S+)%s+(%S+)$")
        if unit and Settings_.SetCCIcon(unit, mode) then
            say(unit .. " crowd-control icon " .. mode)
        else
            usage("cc target|focus off|portrait|beside")
        end
    elseif cmd == "mark" then
        if Settings_.SetMark(arg) then
            say("raid mark " .. arg)
        else
            usage("mark name|top|right (now " .. Frames.markPos .. ")")
        end
    elseif GlassUF.following and (cmd == "body" or cmd == "ramp" or cmd == "look" or tweakByKey(cmd)) then
        say(GlassUF.SuiteStatus())   -- set in Glass UI (#129)
    elseif cmd == "body" then
        if Settings_.SetGlassBody(arg) then
            say("glass body " .. arg .. ": takes effect after /reload")
        else
            usage("body clear|smoked (now " .. GlassUF.body .. ")")
        end
    elseif cmd == "timer" then
        local Timer = GlassUF.Timer
        local what, value = arg:match("^(%S+)%s*(%S*)$")
        if (arg == "on" or arg == "off") and Settings_.SetCombatTimer(arg == "on") then
            say("combat timer " .. arg)
        elseif what == "glow" and (value == "on" or value == "off") then
            Settings_.SetTimerGlow(value == "on")
            say("combat timer glow " .. value)
        elseif what == "sound" and (value == "on" or value == "off") then
            Settings_.SetTimerSound(value == "on")
            say("combat timer sound " .. value)
        elseif what == "sound" and value == "test" then
            say(Timer.TestSound() and "combat timer sound: playing"
                or "combat timer sound: the client refused sound kit " .. Timer.SOUND_KIT)
        else
            usage("timer on|off | glow on|off | sound on|off|test (now " .. (Timer.enabled and "on" or "off")
                .. ", glow " .. (Timer.glow and "on" or "off") .. ", sound " .. (Timer.sound and "on" or "off") .. ")")
        end
    elseif cmd == "flight" then
        if (arg == "on" or arg == "off") and Settings_.SetFlightBar(arg == "on") then
            say("flight on your cast bar " .. arg)
        else
            usage("flight on|off (now " .. (GlassUF.Flight.enabled and "on" or "off") .. ")")
        end
    elseif cmd == "totems" then
        if (arg == "on" or arg == "off") and Settings_.SetTotems(arg == "on") then
            say("totems and hawks over your frame " .. arg)
        else
            usage("totems on|off (now " .. (GlassUF.Totems.enabled and "on" or "off") .. ")")
        end
    elseif cmd == "breath" then
        if (arg == "on" or arg == "off") and Settings_.SetMirrorTimers(arg == "on") then
            say("breath, fatigue and feign death bars " .. arg .. " (Blizzard's follow after /reload)")
        else
            usage("breath on|off (now " .. (GlassUF.Mirror.enabled and "on" or "off") .. ")")
        end
    elseif cmd == "absorb" then
        if (arg == "on" or arg == "off") and Settings_.SetAbsorbs(arg == "on") then
            say("absorb shields on the health bars " .. arg)
        else
            usage("absorb on|off (now " .. (Frames.absorbs and "on" or "off") .. ")")
        end
    elseif cmd == "dots" then
        local o = GlassUF.DotView.options
        local part, val = (arg or ""):match("^(%a+)%s+(%a+)$")
        if arg == "on" or arg == "off" then
            for _, k in ipairs({ "marker", "ticks", "icon", "focus" }) do Settings_.SetDots(k, arg == "on") end
            say("DoT kill estimate " .. arg)
        elseif part and (val == "on" or val == "off") and Settings_.SetDots(part, val == "on") then
            say("DoT kill estimate: " .. part .. " " .. val)
        else
            local function st(k) return k .. " " .. (o[k] and "on" or "off") end
            usage("dots on|off, or marker|ticks|icon|focus on|off (now " .. st("marker") .. ", " .. st("ticks")
                .. ", " .. st("icon") .. ", " .. st("focus") .. ")")
        end
    elseif cmd == "regen" then
        if not GlassUF.FiveSecond.Built() then
            say("regen: for mana users only")
        elseif (arg == "on" or arg == "off") and Settings_.SetManaRegen(arg == "on") then
            say("mana regen segment " .. arg)
        else
            usage("regen on|off (now " .. (GlassUF.FiveSecond.regen and "on" or "off") .. ")")
        end
    elseif cmd == "ramp" then
        if Settings_.SetTrackRamp(arg) then
            say("empty bar ramp: " .. arg)
        elseif not Glass.SetTrackLength then
            say("ramp: needs LibGlass r10 (a newer copy of the library)")
        else
            usage("ramp whole|edge (now " .. (GlassUnitFramesDB.trackRamp or "whole") .. ")")
        end
    elseif cmd == "look" then
        if Settings_.SetLook(arg) then
            say("look " .. arg .. ": takes effect after /reload")
        else
            local failed = GlassUF.SuiteStatus()
            usage("look pearl|clean|classic (now " .. GlassUF.look .. (failed and "; " .. failed or "") .. ")")
        end
    elseif tweakByKey(cmd) then
        local t = tweakByKey(cmd)
        local a = tonumber(arg)
        if Settings_.SetTunable(t, a) then
            say(t.key .. " " .. arg)
        else
            say(string.format("%s %s (now %s)", t.key, rangeText(t), tostring(Glass.STYLE[t.style])))
        end
    elseif cmd == "unlock" or cmd == "move" then
        Settings_.Unlock()
    elseif cmd == "mirror" then
        if arg == "on" or arg == "off" then
            Settings_.SetMirror(arg == "on")
            say("mirror " .. arg)
        else
            usage("mirror on|off  (unlock mode: the player and target frames move as mirror images)")
        end
    elseif cmd == "snap" then
        local which, state = arg:match("^(%S+)%s+(%S+)$")
        local key = (which == "grid" and "snapGrid") or (which == "align" and "snapAlign") or nil
        if key and (state == "on" or state == "off") and Settings_.SetSnap(key, state == "on") then
            say("snap " .. which .. " " .. state)
        else
            usage("snap grid|align on|off  (Alt while dragging places freely)")
        end
    elseif cmd == "preview" then
        Settings_.SetPreview(not GlassUF.Preview.active)
    elseif cmd == "lock" then
        Settings_.Lock()
        say("frames locked")
    elseif cmd == "reset" then
        Settings_.ResetPositions()
    elseif cmd == "scale" then
        local group, value = arg:match("^(%S+)%s+(%S+)$")
        local ok, why, v = false, nil, nil
        if group then ok, why, v = Settings_.SetFrameScale(group, tonumber(value)) end
        if ok then
            -- In combat the queue has already said when it applies.
            if why ~= "combat" then say(string.format("%s frames at scale %g", group, v)) end
        else
            usage(string.format("scale player|target 0.5-2 (now player %g, target %g)",
                Frames.scaleReq.player, Frames.scaleReq.target))
        end
    elseif cmd == "link" then
        if arg == "on" or arg == "off" then
            Settings_.SetGroupLink(arg == "on")
            say("group layout link " .. arg)
        else
            local L = GlassUF.Link
            local now = (L.Status() == "placing" and "on, placing player and target")
                or (L.Status() == "waiting" and "on, waiting for Glass Raid Frames' centred layout") or "off"
            usage("link on|off (now " .. now .. ")")
        end
    elseif cmd == "blizzard" then
        -- Named for what happens to BLIZZARD's frames: "show" brings them back.
        if arg == "show" or arg == "hide" then
            Settings_.SetHideBlizzard(arg == "hide")
            say("Blizzard's frames will be " .. (arg == "hide" and "hidden" or "shown") .. " after /reload")
        else
            -- What is on screen now vs what the next /reload will do.
            local now = Blizzard.active and "hidden" or "shown"
            local next = GlassUnitFramesDB.hideBlizzard and "hidden" or "shown"
            usage("Blizzard's frames are " .. now
                .. (now == next and "" or (", " .. next .. " after /reload"))
                .. ". /guf blizzard show|hide, then /reload")
        end
    elseif cmd == "threat" then
        local action, value = arg:match("^(%S+)%s*(.-)$")
        local T = GlassUF.Threat
        if action == "on" then Settings_.SetThreatMode("group")
        elseif action == "off" or action == "always" or action == "group" then Settings_.SetThreatMode(action)
        elseif action == "sound" and (value == "on" or value == "off") then Settings_.SetThreatSound(value == "on")
        elseif action == "sound" and (value == "tank on" or value == "tank off") then Settings_.SetThreatSoundNeedsTank(value == "tank on")
        elseif action == "expand" and (value == "on" or value == "off") then Settings_.SetThreatExpand(value == "on")
        elseif action == "view" and (value == "compact" or value == "expanded" or value == "auto") then T.SetDisplay(value)
        elseif action == "delay" and tonumber(value) then T.SetHideDelay(tonumber(value))
        elseif action == "preview" then T.Preview(value)
        elseif action == "reset" then T.ResetPositions()
        elseif action == "test" then API.ThreatSound()
        else usage("threat on|off|always (solo combat) | view compact|expanded|auto | delay 0-60 | sound on|off | sound tank on|off (only with a tank) | expand on|off | preview compact|expanded|off | reset | test") end
    elseif cmd == "secrets" then
        secretsReport()
    elseif cmd == "totem" then
        frameReport("TotemFrame", "totem")
    elseif cmd == "frame" and rawArg ~= "" then
        frameReport(rawArg, "frame")
    else
        for _, line in ipairs(HELP) do usage("/guf " .. line) end
        for _, t in ipairs(tweaks()) do usage(string.format("/guf %s %s  - %s (saved)", t.key, rangeText(t), t.help)) end
    end
end

SLASH_GLASSUNITFRAMES1 = "/guf"
SLASH_GLASSUNITFRAMES2 = "/glass"   -- the old name (#188), kept for macros and habits
SlashCmdList.GLASSUNITFRAMES = slash

local boot = CreateFrame("Frame")
boot:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        -- The look first: the knobs, the font and every surface belong to its
        -- instance. Glass UI's suite theme (#129) when following it, else our own.
        local suite, minor = GlassUF.UseSuite(ADDON)
        if not GlassUF.following then
            local saved = type(GlassUnitFramesDB) == "table" and GlassUnitFramesDB or {}
            GlassUF.UseLook(saved.look, saved.glassBody)
            if GlassUF.lookFallback then say("look: " .. GlassUF.lookFallback) end
        end
        local db = ensureDefaults()
        GlassUF.Link.Configure(db)
        GlassUF.Flight.Configure(db)
        Glass.SetFont(db.font)
        -- Before the build, so every bar is born with its ramp (#117). Junk is
        -- forgotten; a saved "edge" an older winning LibGlass can't draw is kept.
        if not GlassUF.following then
            if not GlassUF.RAMPS[db.trackRamp] then db.trackRamp = nil end
            if db.trackRamp then Settings_.SetTrackRamp(db.trackRamp) end
        end
        -- What was built, for Glass UI's page: plain values only. Sent again
        -- whenever the group layout's link changes (#132): a report replaces the last.
        if suite then
            GlassUF.ReportSuite = function()
                local L = GlassUF.Link
                pcall(suite.Report, ADDON, { api = 1, built = GlassUF.following, reason = GlassUF.suiteFailure,
                                             minor = minor,
                                             options = function() return GlassUF.Options and GlassUF.Options.Open() end,
                                             layout = { linked = L.enabled, placing = L.Placing() } })
            end
            GlassUF.ReportSuite()
        end
        -- Secure frames cannot be set up under lockdown. Loading normally runs
        -- before it applies, but do not bet the whole addon on that.
        whenOutOfCombat("build", function()
            Frames.Build(db)
            GlassUF.Movers.Load(db)
            GlassUF.Threat.Configure(db)
            if db.hideBlizzard then Blizzard.HideFor(Frames.byUnit) end
            -- Blizzard's own player cast bar is hidden unless asked (#141).
            if db.hideBlizzardCast then Blizzard.HideFrame("PlayerCastingBarFrame") end
            -- Blizzard's mirror timers, while ours draw them (#151).
            if db.hideBlizzard and GlassUF.Castbar.bars.mirror and db.mirrorTimers ~= false then
                Blizzard.HideFrame("MirrorTimerContainer")
            end
            -- Our combo pips replace Blizzard's (only built for rogues and druids).
            local t = Frames.byUnit.target
            if db.hideBlizzard and t and t.combo then Blizzard.HideFrame("ComboFrame") end
        end, "frames will appear when combat ends")
    elseif event == "PLAYER_ENTERING_WORLD" then
        GlassUF.Preview.OnCombat()   -- a loading screen ends the preview (#109)
        -- The combat zoom's starting state (a /reload in combat, #89).
        GlassUF.Zoom.OnCombat(InCombatLockdown())
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- The preview first (#109): its unit buttons get their watch back while
        -- the lockdown isn't on yet (measured: false inside this handler).
        GlassUF.Preview.OnCombat()
        GlassUF.Movers.OnCombat()   -- unlock mode ends: protected frames can't move in combat
        GlassUF.Zoom.OnCombat(true)   -- then the bars go to their combat spots (#89)
    elseif event == "PLAYER_REGEN_ENABLED" then
        -- Home first, so queued work places bars at home (#89). Before the
        -- lockdown guard: the zoom touches no protected frame, and a REGEN_ENABLED
        -- seen with lockdown still reported must not leave the bars zoomed.
        GlassUF.Zoom.OnCombat(false)
        if InCombatLockdown() then return end   -- trust the lockdown state, not the event
        runPending()
    end
end)
API.RegisterEvents(boot, { "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" })
