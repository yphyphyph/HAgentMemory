#!/usr/bin/env pwsh
# HAgentMemory 一键安装器（Windows PowerShell 7+ / PowerShell 5.1）
# 用法：pwsh scripts/install.ps1 [-DryRun] [-Update] [-Only workbuddy,opencode] [-LinkMemory "<真库路径>"]
[CmdletBinding()]
param(
    [switch]$DryRun,
    [switch]$Update,
    [switch]$Force,
    [switch]$Yes,
    [string]$Only = '',
    [string]$Target = '',
    [string]$LinkMemory = ''
)
$ErrorActionPreference = 'Stop'
$Src = Split-Path $PSScriptRoot -Parent
$SkillName = 'hagentmemory'
$HomeDir = if ($env:USERPROFILE) { $env:USERPROFILE } else { $env:HOME }

if (-not (Test-Path (Join-Path $Src 'SKILL.md'))) { throw "未找到 $Src\SKILL.md" }
if ($LinkMemory) {
    $LinkMemory = $LinkMemory.TrimEnd('\', '/')
    if (-not (Test-Path (Join-Path $LinkMemory 'persona.md'))) { throw "-LinkMemory 指向的目录缺少 persona.md：$LinkMemory" }
    $LinkMemory = (Get-Item $LinkMemory).FullName
}

$Specs = @(
    @{ name = 'claude';    dir = '.claude\skills' },
    @{ name = 'codex';     dir = '.codex\skills' },
    @{ name = 'hermes';    dir = '.hermes\skills' },
    @{ name = 'openclaw';  dir = '.openclaw\skills' },
    @{ name = 'opencode';  dir = '.config\opencode\skills' },
    @{ name = 'workbuddy'; dir = '.workbuddy\skills' },
    @{ name = 'copilot';   dir = '.copilot\skills' },
    @{ name = 'agents';    dir = '.agents\skills' }
)
$OnlyList = if ($Only) { $Only.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ } } else { @() }
$Targets = New-Object System.Collections.ArrayList

function Add-Target([string]$Path, [string]$Label) {
    foreach ($t in $Targets) { if ($t.Path -eq $Path) { return } }
    [void]$Targets.Add(@{ Path = $Path; Label = $Label })
}
function Test-Only([string]$Name) {
    if ($OnlyList.Count -eq 0) { return $true }
    return ($OnlyList -contains $Name)
}

if ($Target) {
    Add-Target $Target 'custom'
}
else {
    foreach ($spec in $Specs) {
        $p = Join-Path $HomeDir $spec.dir
        $parent = Split-Path $p -Parent
        if (-not (Test-Only $spec.name)) { continue }
        if ((Test-Path $p) -or (Test-Path $parent)) { Add-Target $p $spec.name }
    }
    $globs = @((Join-Path $HomeDir '*\skills'), (Join-Path $HomeDir '.*\skills'), (Join-Path $HomeDir '.config\*\skills'), (Join-Path $HomeDir 'AppData\Roaming\*\skills'))
    foreach ($g in $globs) {
        Get-Item -Path $g -ErrorAction SilentlyContinue | Where-Object { $_.PSIsContainer } | ForEach-Object {
            $p = $_.FullName
            if (Test-Only $_.Parent.Name) { Add-Target $p $_.Parent.Name }
        }
    }
}

if ($Targets.Count -eq 0) {
    if ($Yes) { Add-Target (Join-Path $HomeDir 'skills') 'generic' }
    else { throw '未探测到任何技能目录；可用 -Target 指定，或 -Yes 安装到 ~/skills' }
}

Write-Output "探测到 $($Targets.Count) 个目标："
foreach ($t in $Targets) { Write-Output "  - [$($t.Label)] $($t.Path)" }

$Installed = 0
foreach ($t in $Targets) {
    $dest = Join-Path $t.Path $SkillName
    $item = Get-Item -LiteralPath $dest -ErrorAction SilentlyContinue
    if ($item -and ($item.LinkType -eq 'SymbolicLink' -or $item.LinkType -eq 'Junction')) {
        Write-Output "  SKIP [$($t.Label)] 技能目录是软链，拒绝覆盖"
        continue
    }
    if ((Test-Path $dest) -and -not $Update -and -not $Force) {
        $variant = Get-ChildItem -LiteralPath $t.Path -Directory -Filter "$SkillName*" -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne $SkillName }
        if ($variant) {
            Write-Output "  SKIP [$($t.Label)] 存在同源变体 $($variant.Name)，需 -Force"
            continue
        }
    }
    if ($DryRun) {
        Write-Output "  DRYRUN [$($t.Label)] -> $dest"
        continue
    }
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $Src 'SKILL.md') -Destination (Join-Path $dest 'SKILL.md') -Force
    $memDest = Join-Path $dest 'memory'
    if (-not (Test-Path $memDest)) {
        Copy-Item -LiteralPath (Join-Path $Src 'memory') -Destination $memDest -Recurse -Force
    }
    if (-not (Test-Path (Join-Path $dest 'scripts'))) {
        Copy-Item -LiteralPath (Join-Path $Src 'scripts') -Destination (Join-Path $dest 'scripts') -Recurse -Force
    }
    Write-Output "  OK [$($t.Label)] $dest"
    $Installed++

    if ($LinkMemory) {
        $memItem = Get-Item -LiteralPath $memDest -ErrorAction SilentlyContinue
        if ($memItem -and ($memItem.LinkType -eq 'SymbolicLink' -or $memItem.LinkType -eq 'Junction')) {
            $targetPath = (Get-Item -LiteralPath $memDest).Target
            if ($targetPath -eq $LinkMemory) { Write-Output "  LINK [$($t.Label)] 已指向真库，跳过"; continue }
            throw "[$($t.Label)] memory 已指向 $targetPath，拒绝覆盖为 $LinkMemory"
        }
        $backup = Join-Path $t.Path ('.memory-template-backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
        if (Test-Path $memDest) { Move-Item -LiteralPath $memDest -Destination $backup }
        New-Item -ItemType Junction -Path $memDest -Target $LinkMemory | Out-Null
        Write-Output "  LINK [$($t.Label)] memory -> $LinkMemory"
    }
}
Write-Output "INSTALL DONE installed=$Installed dryrun=$DryRun"
