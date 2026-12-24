#!/usr/bin/env pwsh
# 存量记忆迁移：WorkBuddy 本地画像与 OpenCode AGENTS.md → inbox 候选（幂等，不自动晋升）
# 用法：pwsh scripts/migrate-workbuddy.ps1 [-TargetMemoryRoot <真库路径>]
[CmdletBinding()]
param([string]$TargetMemoryRoot = '')
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'UamCore.ps1')

if (-not $TargetMemoryRoot) {
    $resolved = Resolve-UamMemoryRoot -SkillDir (Split-Path $PSScriptRoot -Parent) -EnvRoot $env:UAM_MEMORY_ROOT -Cwd (Get-Location).Path
    if (-not $resolved.Root) { throw "MemoryRoot 解析失败：$($resolved.Reason)" }
    $TargetMemoryRoot = $resolved.Root
}
$inbox = Join-Path $TargetMemoryRoot 'inbox' 'workbuddy-migrated'
New-Item -ItemType Directory -Path $inbox -Force | Out-Null
$stamp = Get-Date -Format 'yyyy-MM-dd'
$created = 0

$sources = @()
$wbMem = Join-Path $HOME '.workbuddy' 'memory'
if (Test-Path $wbMem) {
    Get-ChildItem -LiteralPath $wbMem -File -Filter '*_memory.md' | ForEach-Object { $sources += @{ Path = $_.FullName; Tag = 'workbuddy-profile' } }
}
$opencodeAgents = Join-Path $HOME '.config' 'opencode' 'AGENTS.md'
if (Test-Path $opencodeAgents) { $sources += @{ Path = $opencodeAgents; Tag = 'opencode-agents' } }

foreach ($src in $sources) {
    $raw = Get-Content -LiteralPath $src.Path -Raw -Encoding utf8
    # 剥离 RAW_JSON 区块与隐私标签内容
    $clean = $raw -replace '(?s)<!--\s*RAW_JSON_START.*?RAW_JSON_END\s*-->', ''
    $clean = $clean -replace '(?s)<private>.*?</private>', ''
    $priv = Test-UamPrivacy -Text $clean
    if (-not $priv.Ok) {
        Write-Output "[SKIP] $($src.Path) 含敏感字段，请手工脱敏后再迁移：$(($priv.Hits | ForEach-Object { $_['Rule'] }) -join ',')"
        continue
    }
    $out = Join-Path $inbox ("{0}-{1}.md" -f $stamp, $src.Tag)
    if (Test-Path $out) {
        if ((Get-Content -LiteralPath $out -Raw -Encoding utf8) -eq $clean) { Write-Output "[SKIP] 已存在相同候选：$out"; continue }
        $out = Join-Path $inbox ("{0}-{1}-{2}.md" -f $stamp, $src.Tag, [guid]::NewGuid().ToString('N').Substring(0, 6))
    }
    [System.IO.File]::WriteAllText($out, $clean, (New-Object System.Text.UTF8Encoding($false)))
    Write-Output "[OK] $($src.Path) -> $out"
    $created++
}
Write-Output "MIGRATE DONE created=$created inbox=$inbox"
