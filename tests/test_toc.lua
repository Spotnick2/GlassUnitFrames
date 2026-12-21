-- The manifest, and a quiet login. WowTestKit's Kit.checkToc first
-- (interface, version token, every listed .lua file exists, every line listed
-- once), then GUF's own. The embedded libraries' .xml lines point into Libs/
-- (gitignored, filled by the packager): the harness loads them from their
-- checkouts and fails loudly when one is missing.
dofile("tests/wow_stubs.lua")
dofile("tests/harness.lua")

Kit.checkToc(TOC)
local toc = io.open(TOC):read("*a")
check(toc:find("## SavedVariables: GlassUnitFramesDB", 1, true), "saved variables declared")
check(toc:find("## X-Wago-ID: 4N2bV0NL", 1, true), "the Wago project ID (the Wago app matches an installed addon by it)")
check(toc:find("## X-Curse-Project-ID: 1715351", 1, true), "the CurseForge project ID")
-- The embedded material loads before any of our files: Glass.lua calls
-- LibStub("LibGlass-1.0") at file scope.
eq(tocLines()[1], LIBGLASS_XML, "LibGlass-1.0 loads first")
eq(tocLines()[2], LIBTAXITIME_XML, "LibTaxiTime-1.0 right after it (flight times, #153)")
eq(tocFiles()[1], "Compat.lua", "Compat is the first of our own files")

-- The packager replaces its version keyword in every shipped file, so a
-- literal one in Lua would turn into the release tag (AltStable's bug).
for _, f in ipairs(tocFiles()) do
    check(not io.open(f):read("*a"):find("@project-version@", 1, true), "no literal version keyword in " .. f)
end

-- A development copy says nothing about the client's build at login (#213). The whole sequence, read once from a chat that starts empty:
-- the loading screen's events too, and what a timer would print later.
do
    WoW.reset()
    WoW.addonVersion = "dev"
    local real = GetBuildInfo
    GetBuildInfo = function() return "1.60.1", "99999", "Sep 23 2026", 16001 end
    loadAddon({ beforeLoaded = function() WoW.fire("LOADING_SCREEN_ENABLED") end })
    WoW.fire("LOADING_SCREEN_DISABLED")
    WoW.advance(10)
    eq(GlassUF.API.ClientBuild(), "1.60.1.99999", "the login ran on a build nobody measured")
    GetBuildInfo = real
    local about
    for _, line in ipairs(WoW.chat) do
        if line:lower():find("build", 1, true) or line:find("99999", 1, true) then about = about or line end
    end
    eq(about, nil, "a dev copy prints nothing about the build at login")
end

-- Every texture the material names ships with the library (Libs\LibGlass-1.0\Media
-- in the package; the checkout's Media/ here). GlassUnitFrames has no Media/ of its own.
local root = libGlassRoot()
for size, S in pairs(GlassUF.Glass.SIZES) do
    for _, key in ipairs({ "mask", "rim", "dark", "shadow" }) do
        local f = root .. "/Media/" .. S[key] .. ".tga"
        check(io.open(f, "rb") ~= nil, size .. " texture exists: " .. f)
    end
end
for _, t in ipairs({ "bar_mask", "bar_fill", "gloss", "bar_edge", "grain", "sheen2", "track_fade" }) do
    check(io.open(root .. "/Media/" .. t .. ".tga", "rb") ~= nil, "texture exists: " .. t)
end
for _, path in ipairs({ "Sounds/BoxingArenaSound.ogg", "Sounds/COPYING.txt", "Sounds/README.txt" }) do
    local asset = io.open(path, "rb")
    check(asset ~= nil, "warning sound ships with license and attribution: " .. path)
    if asset then asset:close() end
end
-- Glass.MEDIA points into the embedded copy, where the packager puts it.
eq(GlassUF.Glass.MEDIA, "Interface\\AddOns\\GlassUnitFrames\\Libs\\LibGlass-1.0\\Media\\", "MEDIA is the embedded copy's")

done("test_toc")
