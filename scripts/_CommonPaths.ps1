# Shared path resolution helper for BFV-Offline-Company (zero hardcoded user paths).
# Resolution order: explicit param -> config.json -> env vars -> Frosty config / Steam VDF / Registry -> common defaults.

function Get-BfvGameDirFromSteam {
    $steamPaths = New-Object System.Collections.Generic.List[string]
    foreach ($regPath in @(
        'HKCU:\Software\Valve\Steam',
        'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam',
        'HKLM:\SOFTWARE\Valve\Steam'
    )) {
        try {
            $item = Get-ItemProperty -Path $regPath -ErrorAction SilentlyContinue
            foreach ($prop in @('SteamPath', 'InstallPath')) {
                $val = $item.$prop
                if ($val -and (Test-Path -LiteralPath $val)) {
                    $steamPaths.Add($val)
                }
            }
        } catch {}
    }

    $libRoots = New-Object System.Collections.Generic.List[string]
    foreach ($sp in ($steamPaths | Select-Object -Unique)) {
        $libRoots.Add($sp)
        $vdf = Join-Path $sp 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf) {
            try {
                $raw = [System.IO.File]::ReadAllText($vdf, [System.Text.Encoding]::UTF8)
                foreach ($m in [regex]::Matches($raw, '"path"\s*"([^"]+)"')) {
                    $lp = $m.Groups[1].Value -replace '\\\\', '\'
                    if ($lp -and (Test-Path -LiteralPath $lp)) { $libRoots.Add($lp) }
                }
            } catch {}
        }
    }

    foreach ($lr in ($libRoots | Select-Object -Unique)) {
        $cand = Join-Path $lr 'steamapps\common\Battlefield V'
        if (Test-Path -LiteralPath (Join-Path $cand 'bfv.exe')) { return $cand }
    }
    return $null
}

function Get-BfvOfflineCompanyPaths {
    param(
        [string]$RepoRoot,
        [string]$GameDir = '',
        [string]$FrostyDir = '',
        [string]$FrostyConfig = ''
    )

    if (-not $RepoRoot) {
        $RepoRoot = Split-Path -Parent $PSScriptRoot
    }
    $cfgPath = Join-Path $RepoRoot 'config.json'
    $cfg = @{}
    if (Test-Path -LiteralPath $cfgPath) {
        try {
            $parsed = Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($p in $parsed.PSObject.Properties) { $cfg[$p.Name] = $p.Value }
        } catch {}
    }

    # 1. Resolve FrostyConfig first (it often already knows exact Battlefield V GamePath!)
    $resolvedFrostyCfg = $FrostyConfig
    if (-not $resolvedFrostyCfg -and $cfg.ContainsKey('frostyConfigPath') -and $cfg['frostyConfigPath']) {
        $resolvedFrostyCfg = [string]$cfg['frostyConfigPath']
    }
    if (-not $resolvedFrostyCfg -and $env:BFV_FROSTY_CFG) {
        $resolvedFrostyCfg = $env:BFV_FROSTY_CFG
    }
    if (-not $resolvedFrostyCfg) {
        $candCfg = Join-Path $env:LOCALAPPDATA 'Frosty\manager_config.json'
        if (Test-Path -LiteralPath $candCfg) { $resolvedFrostyCfg = $candCfg }
    }

    # 2. Resolve Battlefield V GameDir
    $resolvedGame = $GameDir
    if (-not $resolvedGame -and $cfg.ContainsKey('gameDir') -and $cfg['gameDir']) {
        $resolvedGame = [string]$cfg['gameDir']
    }
    if (-not $resolvedGame -and $env:BFV_GAME_DIR) {
        $resolvedGame = $env:BFV_GAME_DIR
    }
    if (-not $resolvedGame -and $resolvedFrostyCfg -and (Test-Path -LiteralPath $resolvedFrostyCfg)) {
        try {
            $fc = Get-Content -LiteralPath $resolvedFrostyCfg -Raw -Encoding UTF8 | ConvertFrom-Json
            $gp = $fc.Games.bfv.GamePath
            if ($gp -and (Test-Path -LiteralPath (Join-Path $gp 'bfv.exe'))) { $resolvedGame = [string]$gp }
        } catch {}
    }
    if (-not $resolvedGame) {
        $resolvedGame = Get-BfvGameDirFromSteam
    }
    if (-not $resolvedGame) {
        foreach ($reg in @('HKLM:\SOFTWARE\WOW6432Node\EA Games\Battlefield V', 'HKLM:\SOFTWARE\EA Games\Battlefield V')) {
            try {
                $val = (Get-ItemProperty -Path $reg -ErrorAction SilentlyContinue).'Install Dir'
                if ($val -and (Test-Path -LiteralPath (Join-Path $val 'bfv.exe'))) { $resolvedGame = $val; break }
            } catch {}
        }
    }
    if (-not $resolvedGame) {
        foreach ($cand in @(
            'C:\Program Files (x86)\Steam\steamapps\common\Battlefield V',
            'C:\Program Files\EA Games\Battlefield V'
        )) {
            if (Test-Path -LiteralPath (Join-Path $cand 'bfv.exe')) { $resolvedGame = $cand; break }
        }
    }

    # 3. Resolve FrostyModManager directory (containing FrostySdk.dll)
    $resolvedFrosty = $FrostyDir
    if (-not $resolvedFrosty -and $cfg.ContainsKey('frostyDir') -and $cfg['frostyDir']) {
        $resolvedFrosty = [string]$cfg['frostyDir']
    }
    if (-not $resolvedFrosty -and $env:BFV_FROSTY_DIR) {
        $resolvedFrosty = $env:BFV_FROSTY_DIR
    }
    if (-not $resolvedFrosty) {
        $fmmCands = @(
            (Join-Path $env:LOCALAPPDATA 'BFV-Mod-Kit-V2\FrostyModManager'),
            (Join-Path $RepoRoot 'FrostyModManager'),
            (Join-Path $env:LOCALAPPDATA 'FrostyModManager'),
            'C:\FrostyModManager'
        )
        foreach ($c in $fmmCands) {
            if ($c -and (Test-Path -LiteralPath (Join-Path $c 'FrostySdk.dll'))) {
                $resolvedFrosty = $c
                break
            }
        }
    }
    if (-not $resolvedFrostyCfg -and $resolvedFrosty) {
        $fallbackCfg = Join-Path $resolvedFrosty 'manager_config.json'
        if (Test-Path -LiteralPath $fallbackCfg) { $resolvedFrostyCfg = $fallbackCfg }
        else { $resolvedFrostyCfg = Join-Path $env:LOCALAPPDATA 'Frosty\manager_config.json' }
    }

    # 4. Resolve Browser executable for desktop --app mode (Edge -> Chrome -> system default)
    $resolvedBrowser = ''
    if ($cfg.ContainsKey('browserExe') -and $cfg['browserExe'] -and (Test-Path -LiteralPath $cfg['browserExe'])) {
        $resolvedBrowser = [string]$cfg['browserExe']
    }
    if (-not $resolvedBrowser) {
        $pf86 = [Environment]::GetFolderPath('ProgramFilesX86')
        $pf64 = [Environment]::GetFolderPath('ProgramFiles')
        foreach ($b in @(
            (Join-Path $pf86 'Microsoft\Edge\Application\msedge.exe'),
            (Join-Path $pf64 'Microsoft\Edge\Application\msedge.exe'),
            (Join-Path $pf64 'Google\Chrome\Application\chrome.exe'),
            (Join-Path $pf86 'Google\Chrome\Application\chrome.exe')
        )) {
            if ($b -and (Test-Path -LiteralPath $b)) { $resolvedBrowser = $b; break }
        }
    }

    $port = 18555
    if ($cfg.ContainsKey('port') -and $cfg['port']) {
        try { $port = [int]$cfg['port'] } catch {}
    }

    return [ordered]@{
        RepoRoot      = $RepoRoot
        AppDir        = (Join-Path $RepoRoot 'app')
        ScriptsDir    = (Join-Path $RepoRoot 'scripts')
        AssetsDir     = (Join-Path $RepoRoot 'app\assets')
        ConfigPath    = $cfgPath
        GameDir       = $resolvedGame
        FrostyDir     = $resolvedFrosty
        FrostyConfig  = $resolvedFrostyCfg
        FrostyModsDir = $(if ($resolvedFrosty) { Join-Path $resolvedFrosty 'Mods\bfv' } else { '' })
        BrowserExe    = $resolvedBrowser
        Port          = $port
    }
}
