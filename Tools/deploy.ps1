<#
    deploy.ps1 - Copy GlassUnitFrames (and optionally its probe) into the Forever AddOns folder.

    The repo keeps "## Version: @project-version@" for the packager; the deployed
    copy gets "dev". The repo copy is never modified.

    The glass material is the embedded LibGlass-1.0. The packager fetches it
    into Libs\LibGlass-1.0 (.pkgmeta externals); for a dev copy this script
    hands that job to a LibGlass checkout's own deploy.ps1, which checks the
    checkout, copies only the shipped files and prints its commit. The flight
    times are the embedded LibTaxiTime-1.0 (#153), deployed the same way.

    Which checkouts (#223): each library at its .pkgmeta pin, what the release
    ships. The shared Use-LibAt.ps1 -Pin -KeepSet (References\Tools) makes clean
    cached copies at the pins and prints each one's commit; with -PassThru it
    returns the paths and sets nothing in the session. A variable already set
    wins ($env:LIBGLASS, $env:LIBTAXITIME), so Use-LibAt.ps1 -Lib LibGlass
    -PR <n> -Deploy deploys that pull request. If a pin can't be resolved,
    nothing is deployed. -SiblingLibs skips the pins, to try local library work:
    each library is then its variable, else the sibling checkout (..\LibGlass,
    ..\LibTaxiTime), on whatever branch it is.

    The probes under Tools\<X>Probe are ForeverProbe modules (#112), each
    deployed by the ForeverProbe checkout's own deploy.ps1 -Module
    ($env:FOREVERPROBE, else ..\ForeverProbe; #214): it deploys the host, refuses
    a module that doesn't depend on it, lists a missing file or fails luac -p
    (copying nothing), lints its globals, stamps the copied TOC with
    ## X-FP-Commit and removes files the module no longer lists.

    Usage:
        pwsh Tools/deploy.ps1               # GlassUnitFrames + its LibGlass and LibTaxiTime, at their pins
        pwsh Tools/deploy.ps1 -SiblingLibs  # ...with ..\LibGlass and ..\LibTaxiTime as they are
        pwsh Tools/deploy.ps1 -Probe        # ...and the probes (CastProbe, BarProbe, LayoutProbe, ThreatProbe), with ForeverProbe
        pwsh Tools/deploy.ps1 -ProbeOnly    # just the probes, with ForeverProbe
        pwsh Tools/deploy.ps1 -AddOnsPath "D:\...\_forever_\Interface\AddOns"
#>

param(
    [string]$AddOnsPath = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns",
    [switch]$Probe,
    [switch]$ProbeOnly,
    [switch]$SiblingLibs
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path $AddOnsPath)) { Write-Error "AddOns path not found: $AddOnsPath"; exit 1 }

$Siblings = Split-Path -Parent $RepoRoot
# The embedded libraries: name, env var, repo. Checkout is filled in below.
$Libs = @(
    @{ Name = "LibGlass-1.0"; Env = "LIBGLASS"; Repo = "LibGlass" },
    @{ Name = "LibTaxiTime-1.0"; Env = "LIBTAXITIME"; Repo = "LibTaxiTime" }
)

# Each library's checkout, before anything is copied. Every one must come back
# from Use-LibAt.ps1: one that doesn't (an external missing from .pkgmeta) stops
# the deploy, never a silent sibling (Codex on GlassPanel #199).
function Resolve-Libs {
    if ($SiblingLibs) {
        foreach ($lib in $Libs) {
            $set = [Environment]::GetEnvironmentVariable($lib.Env)
            $lib.Checkout = if ($set) { $set } else { Join-Path $Siblings $lib.Repo }
        }
    } else {
        $useLibAt = "C:\Projects\WoW\References\Tools\Use-LibAt.ps1"
        Write-Host "Libraries at their .pkgmeta pins (-SiblingLibs for the sibling checkouts):" -ForegroundColor Cyan
        $pinned = $null
        try {
            $global:LASTEXITCODE = 0
            $pinned = & $useLibAt -Repo $RepoRoot -Pin -KeepSet -PassThru |
                Where-Object { $_ -is [Collections.IDictionary] } | Select-Object -Last 1
            if ($LASTEXITCODE -ne 0) { $pinned = $null }
        } catch {
            Write-Host $_.Exception.Message -ForegroundColor Red
        }
        $missing = @($Libs | Where-Object { -not ($pinned -and $pinned[$_.Env]) } | ForEach-Object { $_.Env })
        if ($missing) {
            Write-Error "the libraries' pins could not be resolved by $useLibAt (no $($missing -join ', ')); nothing was deployed (-SiblingLibs deploys the sibling checkouts)"
            exit 1
        }
        foreach ($lib in $Libs) { $lib.Checkout = $pinned[$lib.Env] }
    }
    foreach ($lib in $Libs) {
        if (-not (Test-Path -LiteralPath (Join-Path $lib.Checkout "Tools\deploy.ps1"))) {
            Write-Error "$($lib.Name) checkout not found at $($lib.Checkout) (clone github.com/Spotnick2/$($lib.Repo) there, or set `$env:$($lib.Env)); nothing was deployed"
            exit 1
        }
    }
}

# The commit or tag .pkgmeta pins, which is what the packager will ship. A
# checkout elsewhere (-SiblingLibs, or a variable set on purpose) is legitimate,
# but an in-game check then tests something the release won't carry: say so.
. (Join-Path $PSScriptRoot "LibPin.ps1")

function Deploy-Addon {
    $dest = Join-Path $AddOnsPath "GlassUnitFrames"
    # The libraries first: each deploy checks its checkout and may refuse, and a
    # refusal must leave the deployed addon as it was (a new TOC naming a
    # library that never arrived loads no frames at all).
    foreach ($lib in $Libs) {
        Test-LibCheckout (Join-Path $RepoRoot ".pkgmeta") $lib.Name $lib.Checkout "this deploy tests a library the release won't ship"
        & pwsh -NoProfile -File (Join-Path $lib.Checkout "Tools\deploy.ps1") -Addon GlassUnitFrames -AddOnsPath $AddOnsPath
        if ($LASTEXITCODE -ne 0) { Write-Error "$($lib.Name) deploy refused; GlassUnitFrames was not touched"; exit 1 }
    }
    Write-Host "Deploying GlassUnitFrames -> $dest" -ForegroundColor Cyan
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    $files = @("GlassUnitFrames.toc") + (Get-ChildItem -LiteralPath $RepoRoot -Filter "*.lua" | Select-Object -ExpandProperty Name)
    foreach ($f in $files) {
        $src = Join-Path $RepoRoot $f
        if ($f -like "*.toc") {
            (Get-Content -LiteralPath $src -Raw) -replace '## Version: @project-version@', '## Version: dev' |
                Set-Content -LiteralPath (Join-Path $dest $f) -NoNewline
        } else {
            Copy-Item -LiteralPath $src -Destination (Join-Path $dest $f) -Force
        }
        Write-Host "  $f"
    }
    # A Lua file removed from the repo must not linger where the client finds it.
    $soundDest = Join-Path $dest "Sounds"
    New-Item -ItemType Directory -Force -Path $soundDest | Out-Null
    foreach ($soundFile in @("BoxingArenaSound.ogg", "COPYING.txt", "README.txt")) {
        Copy-Item -LiteralPath (Join-Path $RepoRoot "Sounds\$soundFile") -Destination (Join-Path $soundDest $soundFile) -Force
    }
    Get-ChildItem -LiteralPath $dest -File | Where-Object { $files -notcontains $_.Name } | ForEach-Object {
        Write-Host "  removing stale $($_.Name)" -ForegroundColor DarkYellow
        Remove-Item -LiteralPath $_.FullName -Force
    }
    # The textures now ship inside Libs\LibGlass-1.0\Media; the old folder is dead weight.
    $oldMedia = Join-Path $dest "Media"
    if (Test-Path -LiteralPath $oldMedia) {
        Write-Host "  removing stale Media\ (textures now come from LibGlass)" -ForegroundColor DarkYellow
        Remove-Item -LiteralPath $oldMedia -Recurse -Force
    }
}

# The probes, each through ForeverProbe's deploy.ps1 -Module (#214), which
# deploys the host too. A refused module copies nothing and stops here; what was
# deployed before it stays, so the message names it.
$ForeverProbe = if ($env:FOREVERPROBE) { $env:FOREVERPROBE } else { Join-Path (Split-Path -Parent $RepoRoot) "ForeverProbe" }

function Deploy-Probe {
    $hostDeploy = Join-Path $ForeverProbe "Tools\deploy.ps1"
    if (-not (Test-Path -LiteralPath $hostDeploy)) {
        Write-Error "ForeverProbe checkout not found at $ForeverProbe (or set `$env:FOREVERPROBE)"; exit 1
    }
    # A checkout from before ForeverProbe#47 has no -Module: PowerShell would put
    # the argument in $args, deploy only the host and exit 0 (GlassPanel #191).
    if (-not (Get-Command -Name $hostDeploy).Parameters.ContainsKey("Module")) {
        Write-Error "ForeverProbe at $ForeverProbe has no deploy.ps1 -Module (ForeverProbe#47): update that checkout; no probe was deployed"; exit 1
    }
    $done = @(if (-not $ProbeOnly) { "GlassUnitFrames" })
    foreach ($name in @("CastProbe", "BarProbe", "LayoutProbe", "ThreatProbe")) {
        & pwsh -NoProfile -File $hostDeploy -AddOnsPath $AddOnsPath -Module (Join-Path $RepoRoot "Tools\$name")
        if ($LASTEXITCODE -ne 0) {
            $before = if ($done) { "already deployed: $($done -join ', ')" } else { "nothing was deployed" }
            Write-Error "probe deploy refused ($name, the reason is above); $before; $name and the probes after it are as they were"
            exit 1
        }
        $done += $name
    }
    # GlassProbe was retired (#112); an old deployed copy would still load.
    $old = Join-Path $AddOnsPath "GlassProbe"
    if (Test-Path -LiteralPath $old) {
        Write-Host "  NOTE: $old is the retired GlassProbe; delete it when convenient" -ForegroundColor DarkYellow
    }
}

if (-not $ProbeOnly) { Resolve-Libs; Deploy-Addon }
if ($Probe -or $ProbeOnly) { Deploy-Probe }

Write-Host ""
Write-Host "/reload loads changed files and new addon folders alike (ForeverProbe guide, section 7)." -ForegroundColor Yellow
Write-Host "In game:  /console scriptErrors 1   then   /guf help" -ForegroundColor Green
