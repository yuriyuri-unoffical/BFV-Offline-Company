# BFV Offline Company Launcher (portable, zero hardcoded paths)
param([switch]$DryRun)
$ErrorActionPreference = 'Continue'

# Bypass any system proxy for 127.0.0.1 loopback requests
[System.Net.WebRequest]::DefaultWebProxy = $null

$repoRoot = $PSScriptRoot
. (Join-Path $repoRoot 'scripts\_CommonPaths.ps1')
$paths = Get-BfvOfflineCompanyPaths -RepoRoot $repoRoot

$appDir      = $paths.AppDir
$serverPy    = Join-Path $appDir 'server.py'
$browserExe  = $paths.BrowserExe
$edgeProf    = Join-Path $repoRoot 'edge_profile'
$port        = $paths.Port
$url         = "http://127.0.0.1:$port/"
$pingUrl     = "http://127.0.0.1:$port/api/ping"
$shutdownUrl = "http://127.0.0.1:$port/api/shutdown"

function Get-ExpectedBuildId {
    $parts = @('2.7')
    $files = @(
        (Join-Path $appDir 'server.py'),
        (Join-Path $appDir 'official_resolver.py'),
        (Join-Path $appDir 'names_zh.py'),
        (Join-Path $appDir 'data\outfit_exact_map.json'),
        (Join-Path $appDir 'data\weapon_parts.json'),
        (Join-Path $appDir 'data\vehicles_catalog.json'),
        (Join-Path $appDir 'vehicle_exact_map.json'),
        (Join-Path $appDir 'vehicle_structure.json'),
        (Join-Path $repoRoot 'scripts\build_custom_fbmod.ps1')
    )
    foreach ($p in $files) {
        if (Test-Path -LiteralPath $p) {
            $parts += [string](Get-Item -LiteralPath $p).Length
        } else {
            $parts += '0'
        }
    }
    return ($parts -join ':')
}

function Get-ServerPing {
    try {
        $r = Invoke-WebRequest -Uri $pingUrl -UseBasicParsing -TimeoutSec 2 -ErrorAction Stop
        if ($r.StatusCode -eq 200) {
            return ($r.Content | ConvertFrom-Json)
        }
    } catch {}
    return $null
}

function Stop-StaleServer {
    try {
        Invoke-WebRequest -Uri $shutdownUrl -Method Post -Body '{}' -ContentType 'application/json' -UseBasicParsing -TimeoutSec 2 -ErrorAction SilentlyContinue | Out-Null
    } catch {}
    for ($i = 0; $i -lt 15; $i++) {
        Start-Sleep -Milliseconds 200
        if (-not (Get-ServerPing)) { return }
    }
    try {
        Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
            $_.CommandLine -and $_.CommandLine -like '*BFV-Offline-Company*server.py*'
        } | ForEach-Object {
            Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
        }
    } catch {}
    Start-Sleep -Milliseconds 300
}

$pyCmd = (Get-Command 'pythonw.exe' -ErrorAction SilentlyContinue)
if (-not $pyCmd) { $pyCmd = (Get-Command 'python.exe' -ErrorAction SilentlyContinue) }
if (-not $pyCmd) {
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.MessageBox]::Show('Python 3 not found on PATH. Please install Python 3.10+.', 'BFV Offline Company') | Out-Null
    exit 1
}

$expectedBuild = Get-ExpectedBuildId

if ($DryRun) {
    Write-Host "[DryRun] Python:   $($pyCmd.Source)"
    Write-Host "[DryRun] Server:   $serverPy (exists=$(Test-Path $serverPy))"
    Write-Host "[DryRun] Browser:  $(if($browserExe){$browserExe}else{'(Default)'})"
    Write-Host "[DryRun] GameDir:  $($paths.GameDir)"
    Write-Host "[DryRun] Frosty:   $($paths.FrostyDir)"
    Write-Host "[DryRun] BuildId:  $expectedBuild"
    exit 0
}

$ping = Get-ServerPing
if ($ping -and ($ping.buildId -ne $expectedBuild)) {
    Stop-StaleServer
    $ping = $null
}

if (-not $ping) {
    Start-Process -FilePath $pyCmd.Source -ArgumentList "`"$serverPy`"" -WorkingDirectory $appDir -WindowStyle Hidden
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Milliseconds 150
        if (Get-ServerPing) { break }
    }
}

if ($browserExe -and (Test-Path -LiteralPath $browserExe)) {
    New-Item -ItemType Directory -Path $edgeProf -Force | Out-Null
    $argsList = @(
        "--app=$url",
        "--user-data-dir=`"$edgeProf`"",
        '--window-size=1420,900',
        '--no-first-run',
        '--no-default-browser-check',
        '--disable-extensions',
        '--no-proxy-server'
    )
    Start-Process -FilePath $browserExe -ArgumentList $argsList
} else {
    Start-Process $url
}
