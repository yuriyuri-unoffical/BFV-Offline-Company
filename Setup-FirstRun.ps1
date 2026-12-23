# BFV Offline Company - First-Run Setup Wizard
# 1. Auto-detects Battlefield V & FrostyModManager paths and writes local config.json
# 2. Installs the Tonga-Loadout plugin into <BFV>\plugins\Tonga-Loadout and enables it in modlist.txt
# 3. Extracts local UI icons and official Chinese metadata read-only from YOUR OWN Battlefield V installation (never modifies game files)
# 4. Optionally creates a Desktop shortcut to Launch-OfflineCompany.ps1

param(
    [string]$GameDir = '',
    [string]$FrostyDir = '',
    [switch]$SkipExtract,
    [switch]$NoShortcut,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

$repoRoot = $PSScriptRoot
. (Join-Path $repoRoot 'scripts\_CommonPaths.ps1')

$paths = Get-BfvOfflineCompanyPaths -RepoRoot $repoRoot -GameDir $GameDir -FrostyDir $FrostyDir

Write-Host '============================================================' -ForegroundColor Cyan
Write-Host '   BFV Offline Company · 首次运行初始化向导 (Setup-FirstRun)' -ForegroundColor Cyan
Write-Host '============================================================' -ForegroundColor Cyan

if (-not $paths.GameDir -or -not (Test-Path -LiteralPath (Join-Path $paths.GameDir 'bfv.exe'))) {
    if ($DryRun) {
        Write-Host '[DryRun] 未自动检测到 Battlefield V 目录，请通过 -GameDir 指定。' -ForegroundColor Yellow
    } else {
        $paths.GameDir = Read-Host '未自动检测到 Battlefield V 安装目录，请粘贴包含 bfv.exe 的完整路径'
    }
}
if (-not $paths.FrostyDir -or -not (Test-Path -LiteralPath (Join-Path $paths.FrostyDir 'FrostySdk.dll'))) {
    if ($DryRun) {
        Write-Host '[DryRun] 未自动检测到 FrostyModManager 目录，请通过 -FrostyDir 指定。' -ForegroundColor Yellow
    } else {
        $paths.FrostyDir = Read-Host '未自动检测到 FrostyModManager 目录，请粘贴包含 FrostySdk.dll 的完整路径'
    }
}

Write-Host ("  RepoRoot   : " + $paths.RepoRoot)
Write-Host ("  GameDir    : " + $paths.GameDir)
Write-Host ("  FrostyDir  : " + $paths.FrostyDir)
Write-Host ("  FrostyCfg  : " + $paths.FrostyConfig)
Write-Host ("  BrowserExe : " + $(if ($paths.BrowserExe) { $paths.BrowserExe } else { '(Default Browser)' }))

if (-not $paths.GameDir -or -not (Test-Path -LiteralPath (Join-Path $paths.GameDir 'bfv.exe'))) {
    throw "未找到有效 Battlefield V 目录（缺少 bfv.exe）: $($paths.GameDir)"
}
if (-not $paths.FrostyDir -or -not (Test-Path -LiteralPath (Join-Path $paths.FrostyDir 'FrostySdk.dll'))) {
    throw "未找到有效 FrostyModManager 目录（缺少 FrostySdk.dll）: $($paths.FrostyDir)"
}
$bfvCache = Join-Path $paths.FrostyDir 'Caches\bfv.cache'
if (-not (Test-Path -LiteralPath $bfvCache)) {
    Write-Host '[提示] 未检测到 FrostyModManager\Caches\bfv.cache：请先打开一次 FrostyModManager 选择 Battlefield V 建立缓存后再运行提取步骤。' -ForegroundColor Yellow
}

if ($DryRun) {
    Write-Host ''
    Write-Host '[DryRun 完成] 路径探测正常，未修改任何文件。' -ForegroundColor Green
    exit 0
}

# Step 1: Write local config.json (gitignored)
$cfgObj = [ordered]@{
    gameDir          = $paths.GameDir
    frostyDir        = $paths.FrostyDir
    frostyConfigPath = $paths.FrostyConfig
    browserExe       = $paths.BrowserExe
    port             = $paths.Port
    defaultPlayer    = 'Player'
}
$cfgJson = $cfgObj | ConvertTo-Json -Depth 4
[System.IO.File]::WriteAllText($paths.ConfigPath, $cfgJson + "`n", [System.Text.UTF8Encoding]::new($false))
Write-Host "[1/4] 已写入本地配置: $($paths.ConfigPath)" -ForegroundColor Green

# Step 2: Install Tonga-Loadout plugin (preserve existing player data/*.txt!)
$srcPlugin = Join-Path $repoRoot 'tonga-plugin\Tonga-Loadout'
$dstPlugin = Join-Path $paths.GameDir 'plugins\Tonga-Loadout'
$dstServer = Join-Path $dstPlugin 'Server'
$dstData   = Join-Path $dstPlugin 'data'
New-Item -ItemType Directory -Path $dstServer, $dstData -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $srcPlugin 'plugin.json') -Destination (Join-Path $dstPlugin 'plugin.json') -Force
Copy-Item -LiteralPath (Join-Path $srcPlugin 'Server\init.lua') -Destination (Join-Path $dstServer 'init.lua') -Force
Copy-Item -LiteralPath (Join-Path $srcPlugin 'Server\Catalog.lua') -Destination (Join-Path $dstServer 'Catalog.lua') -Force

$modlistPath = Join-Path $paths.GameDir 'plugins\modlist.txt'
if (Test-Path -LiteralPath $modlistPath) {
    $lines = @(Get-Content -LiteralPath $modlistPath -Encoding UTF8)
    if (-not ($lines | Where-Object { $_.Trim() -eq 'Tonga-Loadout' })) {
        $lines += 'Tonga-Loadout'
        [System.IO.File]::WriteAllText($modlistPath, ($lines -join "`n") + "`n", [System.Text.UTF8Encoding]::new($false))
    }
} else {
    [System.IO.File]::WriteAllText($modlistPath, "Tonga-Loadout`n", [System.Text.UTF8Encoding]::new($false))
}
Write-Host "[2/4] 已安装并启用 Tonga-Loadout 插件: $dstPlugin" -ForegroundColor Green

# Step 3: Extract local icons & metadata read-only from user's own BFV installation
if (-not $SkipExtract -and (Test-Path -LiteralPath $bfvCache)) {
    Write-Host '[3/4] 正在从本机正版 Battlefield V 只读提取官方图鉴、图标与载具结构（约 1~2 分钟）...' -ForegroundColor Cyan
    foreach ($scriptName in @(
        'extract_official_data.ps1',
        'extract_vehicle_structure.ps1',
        'build_exact_vehicle_map.ps1',
        'export_set_previews.ps1'
    )) {
        $sp = Join-Path $paths.ScriptsDir $scriptName
        Write-Host "  -> 运行 $scriptName ..." -ForegroundColor Gray
        & powershell -NoProfile -ExecutionPolicy Bypass -File $sp -GameDir $paths.GameDir -FrostyDir $paths.FrostyDir -OutDir $paths.AppDir
        if ($LASTEXITCODE -ne 0) {
            throw "$scriptName 执行失败 (exit $LASTEXITCODE)"
        }
    }
    Write-Host '[3/4] 本机官方图鉴与图标提取完成！' -ForegroundColor Green
} else {
    Write-Host '[3/4] 已跳过本地资产提取（如尚未提取，请先建立 Frosty bfv.cache 后重新运行本脚本）。' -ForegroundColor Yellow
}

# Step 4: Optional Desktop shortcut
if (-not $NoShortcut) {
    try {
        $desk = [Environment]::GetFolderPath('Desktop')
        $lnkPath = Join-Path $desk '战地5 离线连队.lnk'
        $ws = New-Object -ComObject WScript.Shell
        $sc = $ws.CreateShortcut($lnkPath)
        $sc.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
        $sc.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $repoRoot 'Launch-OfflineCompany.ps1')`""
        $sc.WorkingDirectory = $repoRoot
        $sc.Description = 'Battlefield V Offline Company (战地5 离线连队)'
        $sc.Save()
        Write-Host "[4/4] 已创建桌面快捷方式: $lnkPath" -ForegroundColor Green
    } catch {
        Write-Host "[4/4] 创建桌面快捷方式跳过: $_" -ForegroundColor Yellow
    }
}

Write-Host ''
Write-Host '🎉 初始化完成！现在可以运行 Launch-OfflineCompany.ps1 或双击桌面「战地5 离线连队」打开面板。' -ForegroundColor Green
