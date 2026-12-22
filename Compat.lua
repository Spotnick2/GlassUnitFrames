-- Compat.lua: the one place this addon touches client APIs that moved, may be
-- absent, or behave differently on WoW: Forever. Everything else calls through
-- GlassUF.API. Nothing is injected into _G.

GlassUF = GlassUF or {}
local API = {}
GlassUF.API = API

function API.Print(msg)
    print("|cff7fd4ffGlassUF|r " .. msg)
end

-- True for a Retail secret value. Such a value may be handed back to the
-- client (StatusBar, SetFormattedText, SetText) but never compared, added,
-- concatenated, tostring'd or truth-tested in Lua.
function API.IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

-- Threat APIs are optional across clients. Keep the raw returns (possibly
-- secret) separate from the plain pcall result; never stringify an error here.
function API.ThreatCall(name, ...)
    local fn = rawget(_G, name)
    if type(fn) ~= "function" then return false end
    return pcall(fn, ...)
end

function API.ThreatTankRole()
    local util = rawget(_G, "PlayerUtil")
    local fn = type(util) == "table" and rawget(util, "IsPlayerEffectivelyTank")
    if type(fn) == "function" then
        local ok, tank = pcall(fn)
        if ok and not API.IsSecret(tank) then return tank == true end
    end
    local ok, role = API.ThreatCall("UnitGroupRolesAssigned", "player")
    return ok and not API.IsSecret(role) and role == "TANK"
end

function API.ThreatSound()
    local fn = rawget(_G, "PlaySoundFile")
    if type(fn) ~= "function" then return false end
    local ok, played = pcall(fn, "Interface\\AddOns\\GlassUnitFrames\\Sounds\\BoxingArenaSound.ogg", "Master")
    return ok and not API.IsSecret(played) and played == true
end

-- A Blizzard sound kit on the Master channel (the combat timer's, #186). Not
-- every Retail kit exists here: a refused one returns willPlay false (porting
-- guide), and so does this.
function API.PlaySoundKit(kit)
    local fn = rawget(_G, "PlaySound")
    if type(fn) ~= "function" then return false end
    local ok, played = pcall(fn, kit, "Master")
    return ok and not API.IsSecret(played) and played == true
end

function API.ClientBuild()
    local version, build = GetBuildInfo()
    return tostring(version) .. "." .. tostring(build)
end

-- RegisterEvent/RegisterUnitEvent throw on an unknown name and return false
-- on a refusal. Both count as failure, and every failure is reported: a
-- silently missing handler is the bug this exists to prevent.
GlassUF.eventFailures = {}

local function report(name, why)
    table.insert(GlassUF.eventFailures, name .. ": " .. why)
    API.Print("|cffff6060could not register|r " .. name .. " (" .. why .. ")")
end

function API.RegisterEvents(frame, events)
    for _, name in ipairs(events) do
        local ok, registered = pcall(frame.RegisterEvent, frame, name)
        if not ok then report(name, tostring(registered))
        elseif registered == false then report(name, "refused") end
    end
end

function API.RegisterUnitEvents(frame, events, unit)
    for _, name in ipairs(events) do
        local ok, registered = pcall(frame.RegisterUnitEvent, frame, name, unit)
        if not ok then report(name .. "/" .. unit, tostring(registered))
        elseif registered == false then report(name .. "/" .. unit, "refused") end
    end
end

-- Unit buttons register the UP edge only ("AnyUp"), as SUF and DinoUF (which
-- ships on this client) do. The porting guide's both-edges rule was measured
-- on SecureActionButtonTemplate, whose handler picks one edge; the
-- SecureUnitButtonTemplate handler dispatches on every registered edge, so
-- both edges could open the menu on press and toggle it shut on release.
-- Never set "typerelease" either.
function API.UnitButtonClicks()
    return "AnyUp"
end

-- 0..1 fraction -> 0..100, evaluated by the client so a secret health value
-- never meets Lua arithmetic. Built once; nil if the curve API is missing.
local percentCurve
function API.PercentCurve()
    if percentCurve == nil and C_CurveUtil and C_CurveUtil.CreateCurve then
        local curve = C_CurveUtil.CreateCurve()
        local types = Enum and Enum.LuaCurveType
        if types and types.Linear then curve:SetType(types.Linear) end
        curve:AddPoint(0, 0)
        curve:AddPoint(1, 100)
        percentCurve = curve
    end
    return percentCurve or nil
end

-- Health percent (0..100) as whatever the client returns: possibly secret.
function API.HealthPercent(unit)
    local curve = API.PercentCurve()
    if not (curve and UnitHealthPercent) then return nil end
    return UnitHealthPercent(unit, true, curve)
end

-- Power percent (0..100) of the unit's display power, as the client returns it.
function API.PowerPercent(unit)
    local curve = API.PercentCurve()
    if not (curve and UnitPowerPercent) then return nil end
    return UnitPowerPercent(unit, nil, false, curve)
end

-- Opacity for a unit's power display: 0 when the unit has no power left, 1
-- otherwise, computed by the CLIENT from a colour curve over the power
-- fraction, so a secret power or max never meets Lua (DinoUF drives combo
-- points the same way, modules/basecombopoints.lua). The result may itself be
-- secret: hand it straight to SetAlpha. nil if the API is missing.
-- A step colour curve: alpha 0 below `threshold`, 1 at or above it. Step
-- type when the client has it; the extra point just below the threshold makes
-- a linear curve step too (the measured power fade works either way, so
-- nothing may depend on Step existing).
local function stepCurve(threshold)
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then return nil end
    local curve = C_CurveUtil.CreateColorCurve()
    local types = Enum and Enum.LuaCurveType
    if types and types.Step then curve:SetType(types.Step) end
    curve:AddPoint(0, CreateColor(1, 1, 1, 0))
    if threshold > 0.002 then curve:AddPoint(threshold - 0.001, CreateColor(1, 1, 1, 0)) end
    curve:AddPoint(threshold, CreateColor(1, 1, 1, 1))
    return curve
end

-- The client evaluates `curve` over the unit's power fraction; returns the
-- alpha (possibly secret: straight to SetAlpha) or nil.
local function curveAlpha(unit, powerType, unmodified, curve)
    if not (curve and UnitPowerPercent) then return nil end
    local color = UnitPowerPercent(unit, powerType, unmodified, curve)
    if not color then return nil end
    local _, _, _, a = color:GetRGBA()
    return a
end

local visibleCurve
function API.PowerAlpha(unit)
    visibleCurve = visibleCurve or stepCurve(0.001)
    return curveAlpha(unit, nil, false, visibleCurve)
end

-- 1 below full MANA, 0 at full (#94: the five-second strip hides at full).
-- Mana by type, never the current bar: a druid in a form shows rage or energy.
local fullCurve
function API.ManaAlpha(unit)
    if not fullCurve and C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor then
        fullCurve = C_CurveUtil.CreateColorCurve()
        local types = Enum and Enum.LuaCurveType
        if types and types.Step then fullCurve:SetType(types.Step) end
        fullCurve:AddPoint(0, CreateColor(1, 1, 1, 1))
        fullCurve:AddPoint(0.9999, CreateColor(1, 1, 1, 1))
        fullCurve:AddPoint(1, CreateColor(1, 1, 1, 0))
    end
    local pt = Enum and Enum.PowerType
    local mana = (pt and not API.IsSecret(pt.Mana) and pt.Mana) or 0
    return curveAlpha(unit, mana, false, fullCurve)
end

-- CreateFrame with a template that may be missing on this client. A missing
-- template doesn't throw, it returns a bare frame (Priestly, FOREVER-PROBE),
-- so `proof` names a field the template would have made. Returns the frame and
-- whether the template really applied.
function API.SafeFrame(ftype, parent, template, proof)
    local ok, f = pcall(CreateFrame, ftype, nil, parent, template)
    if ok and f then return f, (proof == nil) or f[proof] ~= nil end
    return CreateFrame(ftype, nil, parent), false
end

-- Combo point pip `i` (1-5): lit once the player has i points, evaluated by
-- the client from a step colour curve. DinoUF's
-- Forever path, exactly: UnitPowerPercent("player", 4 /*ComboPoints*/, true,
-- curve) (modules/basecombopoints.lua). The alpha may be secret: straight to
-- SetAlpha. nil if the API is missing.
local COMBO_POINTS = 4
local comboCurves = {}
function API.ComboAlpha(i)
    -- Midway between i-1 and i points, so float rounding (or a strict Step
    -- lookup) at exactly i/5 can't leave pip i dark with i points.
    comboCurves[i] = comboCurves[i] or stepCurve((i - 0.5) / 5)
    return curveAlpha("player", COMBO_POINTS, true, comboCurves[i])
end

-- The one place failures are recorded (first error per key), read by
-- /guf secrets and the tests. Engine, Frames and Auras all report here.
GlassUF.paintFailures = GlassUF.paintFailures or {}
function API.Fail(key, err)
    if GlassUF.paintFailures[key] == nil then GlassUF.paintFailures[key] = tostring(err) end
end

-- A totem slot's LuaDurationObject and whether it's empty (IsZero: a plain or
-- a secret bool), or nil when either can't be had (#224).
local function isZero(d) return d:IsZero() end
function API.TotemDuration(slot)
    local fn = rawget(_G, "GetTotemDuration")
    if not fn then
        API.Fail("totem duration", "no GetTotemDuration on this client")
        return nil
    end
    local ok, d = pcall(fn, slot)
    if not ok then
        API.Fail("totem duration", d)
        return nil
    end
    if API.IsSecret(d) then
        API.Fail("totem duration", "the duration object is secret")
        return nil
    end
    if d == nil then return nil end
    local okZero, empty = pcall(isZero, d)
    if not okZero then
        API.Fail("totem duration", empty)
        return nil
    end
    return d, empty
end

-- A totem slot's icon: maybe secret (straight to SetTexture), nil when unknown.
function API.TotemIcon(slot)
    local fn = rawget(_G, "GetTotemInfo")
    if not fn then return nil end
    local ok, err, _, _, _, icon = pcall(fn, slot)
    if not ok then
        API.Fail("totem info", err)
        return nil
    end
    return icon
end

-- Load a load-on-demand Blizzard addon. Returns true, or false and the reason
-- the client gave (e.g. "DISABLED", "MISSING").
function API.LoadBlizzardAddOn(name)
    if not (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.LoadAddOn) then return false, "no C_AddOns" end
    local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, name)
    if ok and loaded then return true end
    local okL, done, reason = pcall(C_AddOns.LoadAddOn, name)
    if okL and done then return true end
    return false, okL and tostring(reason) or tostring(done)
end

-- Aura-container enums from Blizzard_AuraContainer / FrameXML (not in the
-- dump). Sort: method AND direction, or neither (a method without a
-- direction is rejected by the engine).
function API.AuraSort()
    local m, d = rawget(_G, "AuraContainerSortMethod"), rawget(_G, "AuraContainerSortDirection")
    local method = m and (m.ExpirationOnly or m.Default)
    local dir = d and d.Normal
    if method ~= nil and dir ~= nil then return method, dir end
    return nil, nil
end

-- AnchorUtil flow-layout enums: horizontal axis, and Right/Down growth.
function API.FlowLayout()
    local au = rawget(_G, "AnchorUtil")
    local axis = au and au.FlowLayoutAxis and au.FlowLayoutAxis.Horizontal
    local fd = au and au.FlowDirection
    return axis, fd and fd.Right, fd and fd.Down
end

-- Heal prediction (#13). One calculator per frame, clamped to maximum health
-- when the client offers the mode, so the clip frame does the missing-health
-- cut. Returns nil when the API is absent.
function API.NewHealCalculator()
    -- rawget: an optional API may be absent; a presence check must not assume it.
    local create = rawget(_G, "CreateUnitHealPredictionCalculator")
    if not (create and rawget(_G, "UnitGetDetailedHealPrediction")) then return nil end
    local ok, calc = pcall(create)
    if not ok or not calc then return nil end
    -- DinoUF (incheal.lua, v2.3): on Forever the bar rendered EMPTY until the
    -- overflow percent was set to 1. SetIncomingHealOverflowPercent is in the dump.
    if calc.SetIncomingHealOverflowPercent then pcall(calc.SetIncomingHealOverflowPercent, calc, 1) end
    -- Clamp to maximum health when the enum exists (it is not in the dump).
    local modes = Enum and Enum.UnitIncomingHealClampMode
    if modes and modes.MaximumHealth ~= nil and calc.SetIncomingHealClampMode then
        pcall(calc.SetIncomingHealClampMode, calc, modes.MaximumHealth)
    end
    return calc
end

-- Fill `calc` for `unit` and return (all incoming heals, maximum health), both
-- as the client returns them (secret). GetIncomingHeals' FIRST return is the
-- processed all-healer total ("player" only selects the per-healer breakdown).
function API.IncomingHeals(unit, calc)
    UnitGetDetailedHealPrediction(unit, "player", calc)
    local incoming = calc:GetIncomingHeals()
    return incoming, calc:GetMaximumHealth()
end

-- Damage absorbs (#171): (the unit's absorb shields, maximum health), both as
-- the client returns them. Measured secret in and out of combat on 70790,
-- even with no shield up: they go only to a StatusBar. UnitGetTotalAbsorbs is
-- unclamped (the calculator's GetDamageAbsorbs clamps to MISSING health by
-- default, so a shield at full health would read 0). Nil when it's absent.
function API.HasAbsorbs() return rawget(_G, "UnitGetTotalAbsorbs") ~= nil end
function API.TotalAbsorbs(unit)
    local fn = rawget(_G, "UnitGetTotalAbsorbs")
    if not fn then return nil end
    return fn(unit), UnitHealthMax(unit)
end

-- The client's world latency in seconds (GetNetStats' 4th return, else its
-- 3rd), or nil when unreadable. Only the latency block's fallback (#72): it
-- measured 33 ms where a cast's keypress-to-start took 139 ms.
function API.NetLatency()
    local fn = rawget(_G, "GetNetStats")
    if not fn then return nil end
    local ok, _, _, home, world = pcall(fn)
    if not ok then return nil end
    local function ms(v)
        if API.IsSecret(v) or type(v) ~= "number" or v <= 0 then return nil end
        return v / 1000
    end
    return ms(world) or ms(home)
end

-- Cast/channel timing as a LuaDurationObject, or nil. Lua never reads the
-- start/end numbers; StatusBar:SetTimerDuration animates natively.
function API.CastDuration(unit)
    local d = UnitCastingDuration and UnitCastingDuration(unit)
    if d then return d, false end
    d = UnitChannelDuration and UnitChannelDuration(unit)
    if d then return d, true end
    return nil
end

function API.TimerDirection(channel)
    local dirs = Enum and Enum.StatusBarTimerDirection
    if not dirs then return nil end
    if channel then return dirs.RemainingTime end
    return dirs.ElapsedTime
end

-- Whether a spell can reach a unit: true, false, or nil when unknown (no
-- such API, a throw, a secret, no answer). Never treat nil as out of range
-- (#152). C_Spell.IsSpellInRange(spell, optional unit) -> optional bool.
function API.SpellInRange(spellID, unit)
    local s = rawget(_G, "C_Spell")
    local fn = type(s) == "table" and rawget(s, "IsSpellInRange")
    if type(fn) ~= "function" then return nil end
    local ok, r = pcall(fn, spellID, unit)
    if not ok or API.IsSecret(r) or type(r) ~= "boolean" then return nil end
    return r
end

-- A player's name from their GUID (GetPlayerInfoByGUID's 6th return), plain,
-- or nil. Nothing simple names an NPC (#150).
function API.PlayerNameByGUID(guid)
    local fn = rawget(_G, "GetPlayerInfoByGUID")
    if type(fn) ~= "function" then return nil end
    local ok, name = pcall(function() return select(6, fn(guid)) end)
    if not ok or API.IsSecret(name) or type(name) ~= "string" or name == "" then return nil end
    return name
end

-- Whether a plain name is the unit's, in every form a SENT target can take:
-- the display name (its format unmeasured), the first name, and first +
-- surname (UnitName gives the surname where the realm should be). Used by the
-- cast bar (#72, #152) and the DoT tracker (#175).
local function plainString(v)
    if API.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end
function API.IsNameOf(unit, name)
    if not (name and UnitExists(unit)) then return false end
    local first, surname = UnitName(unit)
    first, surname = plainString(first), plainString(surname)
    return name == plainString(GetUnitName(unit, false)) or name == first
        or (first ~= nil and surname ~= nil and name == first .. " " .. surname)
end

-- Spell power for one school (GetSpellBonusDamage's index, 2..7), plain or
-- nil (#175). Measured: plain out of combat and inside PLAYER_REGEN_DISABLED,
-- secret in combat (porting guide, "Damage over time").
function API.SpellPower(index)
    local fn = rawget(_G, "GetSpellBonusDamage")
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, index)
    if not ok or API.IsSecret(v) or type(v) ~= "number" then return nil end
    return v
end

-- Whether the player can attack the unit: plain true only (#175). Unknown
-- (absent, a throw, a secret) is false: nothing is tracked or drawn for it.
function API.CanAttack(unit)
    local fn = rawget(_G, "UnitCanAttack")
    if type(fn) ~= "function" then return false end
    local ok, v = pcall(fn, "player", unit)
    return ok and not API.IsSecret(v) and v == true
end

-- The player's combo points (power type 4), plain or nil (#175). A priest's
-- read plain in combat; a rogue's or druid's is unmeasured.
function API.ComboPoints()
    local ok, v = pcall(UnitPower, "player", 4)
    if not ok or API.IsSecret(v) or type(v) ~= "number" then return nil end
    return v
end

-- The global cooldown as a LuaDurationObject, or nil (#149). Retail's GCD
-- spell (61304) never read active on Forever (porting guide, NodeRadar), so
-- the spell just cast answers too: its cooldown IS the GCD while isOnGCD is
-- true (NeverSecret, trusted only inside SPELL_UPDATE_COOLDOWN, which is where
-- this is called). A spell with a cooldown of its own reads false: no GCD.
API.GCD_SPELL = 61304
function API.GCDDuration(spellID)
    local s = rawget(_G, "C_Spell")
    if type(s) ~= "table" then return nil end
    local info, dur = rawget(s, "GetSpellCooldown"), rawget(s, "GetSpellCooldownDuration")
    if type(info) ~= "function" or type(dur) ~= "function" then return nil end
    for _, id in ipairs({ API.GCD_SPELL, spellID }) do
        local ok, cd = pcall(info, id)
        if ok and type(cd) == "table" and not API.IsSecret(cd) then
            -- The GCD spell's own cooldown is the GCD; another spell's is only
            -- while the client says it's on the GCD.
            local on = cd.isOnGCD
            if id == API.GCD_SPELL then on = cd.isActive end
            if not API.IsSecret(on) and on == true then
                local okD, d = pcall(dur, id)
                if okD and not API.IsSecret(d) and d ~= nil then return d end
            end
        end
    end
    return nil
end

-- Class colour from the documented API (RAID_CLASS_COLORS is a FrameXML
-- table the dump cannot confirm). Returns r, g, b or nil.
function API.ClassColor(classFile)
    if API.IsSecret(classFile) then return nil end   -- before ANY test of it
    if not (classFile and C_ClassColor and C_ClassColor.GetClassColor) then return nil end
    local c = C_ClassColor.GetClassColor(classFile)
    if c then return c.r, c.g, c.b end
    return nil
end
