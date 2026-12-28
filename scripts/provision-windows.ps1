<#
.SYNOPSIS
    Automated one-time USB provisioning for turning any Android device into a 24/7 headless homelab (Windows).
.DESCRIPTION
    Automates the tricky Android 12+ / vendor USB steps without rooting:
      1. Auto-detects adb.exe (including inside WinGet scrcpy packages).
      2. Optionally downloads matching official GitHub Releases APKs (Termux, Termux:Boot, Termux:API).
      3. Disables Android 12+ Phantom Process Killer (max_phantom_processes = 2147483647).
      4. Optionally toggles off Play Protect ADB verification for Termux:Boot.
      5. Installs base Termux first using --no-streaming for reliable large transfers.
      6. Whitelists Termux & Tailscale packages from Doze and grants SYSTEM_ALERT_WINDOW (Appear on top).
      7. Optionally launches scrcpy with the display turned off (--turn-screen-off).
.EXAMPLE
    Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
    .\scripts\provision-windows.ps1 -DownloadApks -BypassPlayProtectAdb -LaunchScrcpy
.EXAMPLE
    .\scripts\provision-windows.ps1 -ApkDir "$env:USERPROFILE\Downloads" -LaunchScrcpy
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [switch]$DownloadApks,

    [Parameter(Mandatory = $false)]
    [string]$ApkDir = "",

    [Parameter(Mandatory = $false)]
    [string]$ApkPattern = "*termux*.apk",

    [Parameter(Mandatory = $false)]
    [switch]$BypassPlayProtectAdb,

    [Parameter(Mandatory = $false)]
    [switch]$LaunchScrcpy,

    [Parameter(Mandatory = $false)]
    [switch]$SkipPhantomFix
)

$ErrorActionPreference = 'Stop'

function Assert-Command {
    param([string]$Name)
    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "Required command '$Name' was not found on PATH. Install via 'winget install Genymobile.scrcpy' and open a NEW PowerShell window."
    }
}

function Download-LatestGitHubApk {
    param(
        [string]$Repo,
        [string]$PreferredRegex,
        [string]$DestDir
    )
    $apiUrl = "https://api.github.com/repos/$Repo/releases/latest"
    Write-Host "  Fetching latest release metadata for $Repo..." -ForegroundColor DarkCyan
    $release = Invoke-RestMethod -Uri $apiUrl -Headers @{ "User-Agent" = "android-homelab-provisioner" }
    $asset = $release.assets | Where-Object { $_.name -match '\.apk$' -and $_.name -match $PreferredRegex } | Select-Object -First 1
    if (-not $asset) {
        $asset = $release.assets | Where-Object { $_.name -match '\.apk$' } | Select-Object -First 1
    }
    if (-not $asset) {
        throw "No .apk asset found in latest release of $Repo."
    }
    $outPath = Join-Path $DestDir $asset.name
    if (Test-Path $outPath) {
        Write-Host "  Already downloaded: $($asset.name)" -ForegroundColor Green
    } else {
        Write-Host "  Downloading $($asset.name)..." -ForegroundColor Cyan
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $outPath -UseBasicParsing
    }
}

Write-Host "==> Checking required tools..." -ForegroundColor Cyan
if (-not (Get-Command "adb" -ErrorAction SilentlyContinue)) {
    $wingetAdb = Get-ChildItem -Path "$env:LOCALAPPDATA\Microsoft\WinGet\Packages" -Filter "adb.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($wingetAdb) {
        $env:PATH = "$($wingetAdb.DirectoryName);$env:PATH"
        Write-Host "Found adb via WinGet package: $($wingetAdb.DirectoryName)" -ForegroundColor Green
    }
}
Assert-Command "adb"
if ($LaunchScrcpy) {
    Assert-Command "scrcpy"
}

Write-Host "==> Checking connected ADB device..." -ForegroundColor Cyan
$devicesOutput = adb devices | Select-String -Pattern "\tdevice$"
if (-not $devicesOutput) {
    throw "No authorized Android device found. Connect via USB-C, enable USB Debugging, and authorize this computer."
}
$model = (adb shell "getprop ro.product.model").Trim()
$androidVer = (adb shell "getprop ro.build.version.release").Trim()
Write-Host "Connected: $($devicesOutput -join ', ') ($model, Android $androidVer)" -ForegroundColor Green

if ($DownloadApks) {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $ApkDir = Join-Path $repoRoot "downloads"
    if (-not (Test-Path $ApkDir)) {
        New-Item -ItemType Directory -Path $ApkDir | Out-Null
    }
    Write-Host "==> Downloading matching official GitHub Termux APKs into '$ApkDir'..." -ForegroundColor Cyan
    $abi = (adb shell "getprop ro.product.cpu.abi").Trim()
    $archRegex = if ($abi -match "arm64") { "arm64-v8a|universal" } else { "universal" }
    Download-LatestGitHubApk -Repo "termux/termux-app"  -PreferredRegex $archRegex -DestDir $ApkDir
    Download-LatestGitHubApk -Repo "termux/termux-boot" -PreferredRegex "apk"      -DestDir $ApkDir
    Download-LatestGitHubApk -Repo "termux/termux-api"  -PreferredRegex "apk"      -DestDir $ApkDir
}

if (-not $SkipPhantomFix) {
    Write-Host "==> Disabling Android 12+ Phantom Process Killer..." -ForegroundColor Cyan
    adb shell "/system/bin/device_config set_sync_disabled_for_tests persistent"
    adb shell "/system/bin/device_config put activity_manager max_phantom_processes 2147483647"
    adb shell "settings put global settings_enable_monitor_phantom_procs false"
    $maxProcs = (adb shell "/system/bin/device_config get activity_manager max_phantom_processes").Trim()
    Write-Host "Verified max_phantom_processes = $maxProcs" -ForegroundColor Green
}

if ($BypassPlayProtectAdb) {
    Write-Host "==> Disabling ADB package verification (avoids Termux:Boot Play Protect false positive)..." -ForegroundColor Cyan
    adb shell "settings put global verifier_verify_adb_installs 0"
}

if ($ApkDir -ne "") {
    if (-not (Test-Path $ApkDir)) {
        throw "ApkDir '$ApkDir' does not exist."
    }
    $apks = Get-ChildItem -Path $ApkDir -Filter $ApkPattern | Sort-Object {
        if ($_.Name -match '^com\.termux_|^termux-app') { 0 } else { 1 }
    }, Name
    if ($apks.Count -eq 0) {
        Write-Warning "No APK files matching '$ApkPattern' found in '$ApkDir'."
    } else {
        Write-Host "==> Installing $($apks.Count) APK(s) via --no-streaming..." -ForegroundColor Cyan
        foreach ($apk in $apks) {
            Write-Host "  Installing $($apk.Name)..."
            adb install -r --no-streaming $apk.FullName
            if ($LASTEXITCODE -ne 0) {
                throw "Failed to install $($apk.Name). Re-seat the USB cable (prefer a rear USB port) and retry."
            }
        }
    }
}

Write-Host "==> Adding Termux & Tailscale packages to Android Doze whitelist..." -ForegroundColor Cyan
foreach ($pkg in @("com.termux", "com.termux.boot", "com.termux.api", "com.tailscale.ipn")) {
    $installed = adb shell "pm list packages $pkg"
    if ($installed -match $pkg) {
        adb shell "dumpsys deviceidle whitelist +$pkg" | Out-Null
        Write-Host "  Whitelisted: $pkg" -ForegroundColor Green
    } else {
        Write-Warning "  Not installed yet (skipping whitelist): $pkg"
    }
}

Write-Host "==> Granting SYSTEM_ALERT_WINDOW (Appear on top) for Android 12+ Termux:Boot..." -ForegroundColor Cyan
foreach ($pkg in @("com.termux", "com.termux.boot")) {
    $installed = adb shell "pm list packages $pkg"
    if ($installed -match $pkg) {
        adb shell "appops set $pkg SYSTEM_ALERT_WINDOW allow"
        Write-Host "  Allowed Appear on top: $pkg" -ForegroundColor Green
    }
}

Write-Host "==> USB provisioning complete!" -ForegroundColor Green
Write-Host "Next inside scrcpy: open Termux:Boot once, set Battery -> Unrestricted, then run 'pkg install openssh && passwd && whoami && sshd' in Termux." -ForegroundColor Yellow

if ($LaunchScrcpy) {
    Write-Host "==> Launching scrcpy with display turned off..." -ForegroundColor Cyan
    scrcpy --turn-screen-off --stay-awake --window-title "Android Homelab ($model)"
}
