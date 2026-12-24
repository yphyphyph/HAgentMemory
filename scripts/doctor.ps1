#!/usr/bin/env pwsh
# HAgentMemory 记忆库体检（9 类检查）
# 用法：pwsh scripts/doctor.ps1 <真库路径> [-Strict]
[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$MemoryRoot = '',
    [switch]$Strict
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'UamCore.ps1')

if (-not $MemoryRoot) {
    $resolved = Resolve-UamMemoryRoot -SkillDir (Split-Path $PSScriptRoot -Parent) -EnvRoot $env:UAM_MEMORY_ROOT -Cwd (Get-Location).Path
    if (-not $resolved.Root) { throw "MemoryRoot 解析失败：$($resolved.Reason)" }
    $MemoryRoot = $resolved.Root
}
if (-not (Test-Path (Join-Path $MemoryRoot 'persona.md'))) { throw "缺少 persona.md：$MemoryRoot" }

$errors = 0
$warnings = 0
function Report([string]$Level, [string]$Code, [string]$Msg) {
    if ($Level -eq 'ERROR') { $script:errors++ }
    elseif ($Level -eq 'WARN') { $script:warnings++ }
    Write-Output "[$Level] $Code $Msg"
}

$persona = Get-Content -LiteralPath (Join-Path $MemoryRoot 'persona.md') -Raw -Encoding utf8
$personaBytes = [System.Text.Encoding]::UTF8.GetByteCount($persona)
if ($personaBytes -gt 3072) { Report 'WARN' 'A1' "persona.md 超出建议基线 3072B（当前 ${personaBytes}B），细节下沉为原子记忆" }
else { Report 'OK' 'A1' "persona.md ${personaBytes}B" }

$atomDir = Join-Path $MemoryRoot 'atoms'
$atomFiles = if (Test-Path $atomDir) { @(Get-ChildItem -LiteralPath $atomDir -File -Filter '*.md' | Where-Object { $_.Name -notlike '_*' }) } else { @() }
$atomBytes = ($atomFiles | Measure-Object -Property Length -Sum).Sum
if ($null -eq $atomBytes) { $atomBytes = 0 }
if ($atomFiles.Count -gt 100 -or $atomBytes -gt 262144) { Report 'ERROR' 'A2' "atoms 超限：$($atomFiles.Count) 条 / ${atomBytes}B（上限 100 条 / 262144B）" }
else { Report 'OK' 'A2' "atoms $($atomFiles.Count) 条 / ${atomBytes}B" }

$parsed = @{}
$firstLines = @{}
foreach ($f in $atomFiles) {
    $content = Get-Content -LiteralPath $f.FullName -Raw -Encoding utf8
    $v = Test-UamAtomSchema -Content $content
    if (-not $v.Ok) { Report 'ERROR' 'B1' "$($f.Name) $($v.Errors -join '; ')" }
    $fm = Get-UamFrontmatter -Content $content
    $parsed[$f.Name] = $fm
    $body = ($content -split "`r?`n" | Where-Object { $_ -and $_ -notmatch '^---' } | Select-Object -First 1)
    if ($body -and $firstLines.ContainsKey($body)) { Report 'WARN' 'F1' "重复首句：$($f.Name) 与 $($firstLines[$body])" }
    else { if ($body) { $firstLines[$body] = $f.Name } }

    $prio = if ($fm.ContainsKey('priority')) { [int]$fm['priority'] } else { 0 }
    $conf = if ($fm.ContainsKey('confidence')) { [double]$fm['confidence'] } else { 0.0 }
    $status = if ($fm.ContainsKey('status')) { [string]$fm['status'] } else { '' }
    if ($prio -ge 6 -and ($conf -lt 0.6 -or $status -eq 'candidate')) { Report 'WARN' 'C1' "$($f.Name) 双轴失衡：priority=$prio confidence=$conf status=$status" }
    if ($prio -ge 6) {
        $verified = if ($fm.ContainsKey('verified')) { [string]$fm['verified'] } else { '' }
        if (-not $verified) { Report 'WARN' 'D1' "$($f.Name) priority>=6 缺少 verified" }
        else {
            $dt = [datetime]::MinValue
            if ([datetime]::TryParse($verified, [ref]$dt)) {
                if (((Get-Date) - $dt).TotalDays -gt 180) { Report 'WARN' 'D2' "$($f.Name) 超过 180 天未复核（$verified）" }
            }
        }
    }
    else { Report 'OK' 'I1' "淘汰候选：$($f.Name) priority=$prio" }
    if ($fm.ContainsKey('superseded_by') -and $fm['superseded_by']) {
        foreach ($refId in @($fm['superseded_by'])) {
            if ($refId -and -not ($parsed.Values | Where-Object { $_['id'] -eq $refId })) {
                Report 'WARN' 'E1' "$($f.Name) 的 superseded_by 指向未知 id：$refId（可能在历史版本中）"
            }
        }
    }
    $priv = Test-UamPrivacy -Text $content
    if (-not $priv.Ok) { Report 'ERROR' 'J1' "$($f.Name) 隐私命中：$(($priv.Hits | ForEach-Object { $_['Rule'] }) -join ',')" }
}

$inboxDir = Join-Path $MemoryRoot 'inbox'
if (Test-Path $inboxDir) {
    Get-ChildItem -LiteralPath $inboxDir -Directory | ForEach-Object {
        $n = @(Get-ChildItem -LiteralPath $_.FullName -File -Filter '*.md').Count
        if ($n -gt 10) { Report 'WARN' 'G1' "inbox/$($_.Name) 积压 $n 条候选" }
    }
}

$atoms = @()
foreach ($f in $atomFiles) {
    $fm = $parsed[$f.Name]
    $atoms += @{
        Name = $f.Name
        Priority = if ($fm.ContainsKey('priority')) { [int]$fm['priority'] } else { 0 }
        Confidence = if ($fm.ContainsKey('confidence')) { [double]$fm['confidence'] } else { 0.0 }
        Status = if ($fm.ContainsKey('status')) { [string]$fm['status'] } else { '' }
        Scope = if ($fm.ContainsKey('scope')) { [string]$fm['scope'] } else { 'global' }
        Visibility = if ($fm.ContainsKey('visibility')) { [string]$fm['visibility'] } else { 'personal' }
        Tags = if ($fm.ContainsKey('tags')) { @($fm['tags']) } else { @() }
        Bytes = $f.Length
        SupersededBy = if ($fm.ContainsKey('superseded_by')) { [string]$fm['superseded_by'] } else { '' }
    }
}
$plan = Get-UamInjectionPlan -PersonaBytes $personaBytes -Atoms $atoms -TaskTags @() -Project 'global'
if ($plan.TotalBytes -gt 1536) { Report 'WARN' 'K1' "注入原子超预算：$($plan.TotalBytes)B > 1536B" }
else { Report 'OK' 'K1' "注入预算模拟 $($plan.TotalBytes)B" }

Write-Output ("DOCTOR SUMMARY errors={0} warnings={1}" -f $errors, $warnings)
if ($errors -gt 0 -or ($Strict -and $warnings -gt 0)) { exit 1 }
