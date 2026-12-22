-- The totem icons (#224): the player's filled totem slots (a shaman's totems,
-- a hunter's hawks) over the player's frame, drawn from duration objects,
-- nothing secret read, off by default.
dofile("tests/wow_stubs.lua")
dofile("tests/harness.lua")

standardUnits()
WoW.totems = { [2] = { duration = 18, icon = 111 } }
loadAddon()
local Totems, S = GlassUF.Totems, GlassUF.Settings
local c = Totems._test.bar()
local pl = button("player")
local function changed(slot) WoW.fire("PLAYER_TOTEM_UPDATE", slot) end
local function shown()
    local n = 0
    for _, i in ipairs(c.icons) do if i.frame:IsShown() then n = n + 1 end end
    return n
end

-- Off by default.
check(c ~= nil and not Totems.enabled, "built, off")
eq(GlassUnitFramesDB.totems, nil, "nothing saved")
changed(2)
check(not c.host:IsShown(), "off: a totem shows nothing")

-- On: what's already up shows at once.
check(S.SetTotems(true), "on")
eq(GlassUnitFramesDB.totems, true, "saved")
check(c.host:IsShown(), "shown")
eq(shown(), 1, "one icon")
eq(c.host._points[1][2], pl.body, "on the body, not the button")
eq(c.host._points[1][3], "TOPRIGHT", "over its right end (the pet is under it)")
local first = c.icons[1]
eq(first.icon._file, 111, "the slot's icon")
eq(first.cooldown._duration:GetTotalDuration(), 18, "its duration on the swipe")
eq(textOf(first.text), "18", "the seconds left")
WoW.tick(5)
eq(textOf(first.text), "13", "counting down")

-- The second hawk packs beside the first; the first gone, it takes its place.
WoW.totems[3] = { duration = 18, icon = 222 }
changed(3)
eq(shown(), 2, "two hawks")
eq(c.icons[2].icon._file, 222, "the second beside the first")
local two = c.host._width
WoW.totems[2] = nil
changed(2)
eq(shown(), 1, "one left")
eq(first.icon._file, 222, "moved to the first place")
check(c.host._width < two, "and the row narrows")

-- Minutes for a long totem; a question mark when the client names no icon.
WoW.totems[3] = { duration = 120, noInfo = true }
changed(3)
eq(textOf(first.text), "2m", "minutes")
check(tostring(first.icon._file):find("QuestionMark"), "no info: a question mark")

-- In combat: drawn live, nothing protected touched.
WoW.combat = true
WoW.totems = { [1] = { duration = 60, icon = 1 }, [2] = { duration = 60, icon = 2 },
               [3] = { duration = 60, icon = 3 }, [4] = { duration = 60, icon = 4 } }
changed(1)
eq(shown(), 4, "four totems in combat")
WoW.totems = {}
changed(1)
check(not c.host:IsShown() and shown() == 0, "none: hidden")
eq(#WoW.blocked, 0, "nothing protected touched")

-- Everything secret: each slot keeps its place, the client picks its opacity.
WoW.secretFields.totem = true
changed(1)
eq(shown(), 4, "secret: every slot placed")
check(WoW.IsSecret(first.icon._file), "the secret icon handed to the texture")
check(WoW.IsSecret(first.frame._alphaFrom[1]), "the secret empty flag handed to the client")
eq(first.frame._alphaFrom[2], 0, "empty: invisible")
eq(first.frame._alphaFrom[3], 1, "filled: opaque")
check(type(textOf(first.text)) == "table", "the time formatted by the client")
WoW.tick(0.2)
WoW.secretFields.totem = nil
WoW.totems = { [1] = { duration = 60, icon = 1 } }
first.frame._alpha = 0
changed(1)
eq(first.frame._alpha, 1, "readable again: opaque")
eq(shown(), 1, "and only the filled slot")
WoW.combat = false
eq(next(GlassUF.paintFailures), nil, "no failures so far")

-- Preview: two hawks, looping; the real slots after it.
S.SetPreview(true)
eq(shown(), 2, "a preview shows two")
eq(first.icon._file, 132158, "hawks")
changed(1)
eq(shown(), 2, "a real totem update doesn't replace them")
WoW.tick(13)
eq(first.cooldown._duration:GetRemainingDuration(), 18, "the sample starts again")
S.SetPreview(false)
eq(shown(), 1, "preview off: the real slot")
eq(first.icon._file, 1, "its icon")

-- Off again: hidden, and events ignored.
S.SetTotems(false)
eq(GlassUnitFramesDB.totems, nil, "off isn't saved")
changed(1)
check(not c.host:IsShown(), "off: hidden")
S.SetPreview(true)
check(not c.host:IsShown(), "off: nothing in a preview")
S.SetPreview(false)

-- The command and the options switch.
SlashCmdList.GLASSUNITFRAMES("totems on")
check(Totems.enabled, "/guf totems on")
SlashCmdList.GLASSUNITFRAMES("totems")
local O = GlassUF.Options
O._test.panel:Show()
local box = O._test.controls.totems
check(box ~= nil and box:GetChecked(), "the options switch, on")
box:SetChecked(false)
box._scripts.OnClick(box)
check(not Totems.enabled, "turns it off")

-- A client that throws: recorded, nothing shown.
S.SetTotems(true)
WoW.totems = { [1] = "error" }
changed(1)
check(not c.host:IsShown(), "a throwing slot shows nothing")
check(GlassUF.paintFailures["totem duration"] ~= nil, "and is recorded")

-- Saved on at load.
WoW.reset(); standardUnits(); GlassUF = nil
WoW.totems = { [3] = { duration = 18, icon = 5 } }
loadAddon({ db = { totems = true } })
check(GlassUF.Totems._test.bar().host:IsShown(), "saved on: shown at load")
eq(next(GlassUF.paintFailures), nil, "no failures")
done("test_totems")
