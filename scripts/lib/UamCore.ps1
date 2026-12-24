#!/usr/bin/env pwsh
# HAgentMemory 确定性规则核心（纯函数，零外部依赖）
# 所有规则判定集中在此文件，供协议、安装器、体检与同步脚本共用。

function Resolve-UamMemoryRoot {
    param(
        [Parameter(Mandatory)][string]$SkillDir,
        [string]$EnvRoot = '',
        [string]$Cwd = ''
    )
    if ($EnvRoot) {
        $candidate = [System.IO.Path]::GetFullPath($EnvRoot)
        if (Test-Path (Join-Path $candidate 'persona.md')) {
            return @{ Root = $candidate; Reason = 'env_root' }
        }
        return @{ Root = $null; Reason = 'env_root_missing_persona' }
    }
    $candidate = Join-Path ([System.IO.Path]::GetFullPath($SkillDir)) 'memory'
    if (Test-Path (Join-Path $candidate 'persona.md')) {
        return @{ Root = $candidate; Reason = 'skill_memory' }
    }
    # 禁止以当前工作目录作为回退：发现 CWD 下有 persona.md 时给出明确诊断原因
    if ($Cwd -and (Test-Path (Join-Path $Cwd 'persona.md'))) {
        return @{ Root = $null; Reason = 'cwd_forbidden' }
    }
    return @{ Root = $null; Reason = 'skill_memory_missing_persona' }
}

function Get-UamFrontmatter {
    param([Parameter(Mandatory)][string]$Content)
    $result = @{}
    $lines = $Content -split "`r?`n"
    if ($lines.Count -eq 0 -or $lines[0].Trim() -ne '---') { return $result }
    for ($i = 1; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line.Trim() -eq '---') { break }
        if ($line -match '^\s*#') { continue }
        if ($line -match '^\s*([A-Za-z0-9_-]+)\s*:\s*(.*)$') {
            $key = $Matches[1]
            $val = $Matches[2].Trim()
            if ($val -match '^\[(.*)\]$') {
                $items = $Matches[1] -split ',' | ForEach-Object { $_.Trim().Trim('"', "'") } | Where-Object { $_ }
                $result[$key] = @($items)
            }
            else {
                $result[$key] = $val.Trim('"', "'")
            }
        }
    }
    return $result
}

function Test-UamFrontmatterClosed {
    param([Parameter(Mandatory)][string]$Content)
    $lines = $Content -split "`r?`n"
    if ($lines.Count -lt 2 -or $lines[0].Trim() -ne '---') { return $false }
    for ($i = 1; $i -lt $lines.Count; $i++) {
        if ($lines[$i].Trim() -eq '---') { return $true }
    }
    return $false
}

function Test-UamAtomSchema {
    param([Parameter(Mandatory)][string]$Content)
    $errors = @()
    if (-not (Test-UamFrontmatterClosed -Content $Content)) {
        return @{ Ok = $false; Errors = @('frontmatter 未闭合或缺失') }
    }
    $fm = Get-UamFrontmatter -Content $Content
    foreach ($required in @('id', 'type', 'priority', 'confidence', 'status', 'created', 'updated')) {
        if (-not $fm.ContainsKey($required) -or [string]$fm[$required] -eq '') {
            $errors += "缺少必填字段: $required"
        }
    }
    $validTypes = @('preference', 'fact', 'handling', 'constraint')
    $validStatus = @('candidate', 'active', 'user-accepted', 'superseded', 'archived')
    if ($fm.ContainsKey('type') -and ($validTypes -notcontains $fm['type'])) { $errors += "type 枚举非法: $($fm['type'])" }
    if ($fm.ContainsKey('status') -and ($validStatus -notcontains $fm['status'])) { $errors += "status 枚举非法: $($fm['status'])" }
    if ($fm.ContainsKey('priority')) {
        if ($fm['priority'] -notmatch '^\d+$' -or [int]$fm['priority'] -lt 1 -or [int]$fm['priority'] -gt 10) {
            $errors += "priority 须为 1-10 整数: $($fm['priority'])"
        }
    }
    if ($fm.ContainsKey('confidence')) {
        $c = 0.0
        if (-not [double]::TryParse([string]$fm['confidence'], [ref]$c) -or $c -lt 0 -or $c -gt 1) {
            $errors += "confidence 须为 0-1: $($fm['confidence'])"
        }
    }
    if ($fm.ContainsKey('scope') -and $fm['scope'] -notmatch '^(global|project:[A-Za-z0-9_-]+)$') {
        $errors += "scope 格式非法: $($fm['scope'])"
    }
    if ($fm.ContainsKey('visibility') -and @('personal', 'shared') -notcontains $fm['visibility']) {
        $errors += "visibility 枚举非法: $($fm['visibility'])"
    }
    return @{ Ok = ($errors.Count -eq 0); Errors = $errors }
}

function Get-UamScore {
    param(
        [Parameter(Mandatory)][int]$Relevance,
        [Parameter(Mandatory)][int]$Importance,
        [Parameter(Mandatory)][int]$Timeliness,
        [Parameter(Mandatory)][int]$Confidence,
        [Parameter(Mandatory)][int]$Actionability
    )
    foreach ($pair in @(@('Relevance', $Relevance), @('Importance', $Importance), @('Timeliness', $Timeliness), @('Confidence', $Confidence), @('Actionability', $Actionability))) {
        if ($pair[1] -lt 0 -or $pair[1] -gt 3) { throw "评分维度 $($pair[0]) 超出 0-3: $($pair[1])" }
    }
    $total = $Relevance + $Importance + $Timeliness + $Confidence + $Actionability
    if ($Actionability -lt 2) { return @{ Total = $total; Actionability = $Actionability; Decision = 'reject'; Reason = 'actionability_lt_2' } }
    if ($total -ge 12) { return @{ Total = $total; Actionability = $Actionability; Decision = 'promote'; Reason = 'score_gte_12' } }
    if ($total -ge 7) { return @{ Total = $total; Actionability = $Actionability; Decision = 'summary'; Reason = 'score_7_to_11' } }
    return @{ Total = $total; Actionability = $Actionability; Decision = 'discard'; Reason = 'score_lt_7' }
}

function Get-UamInjectionPlan {
    param(
        [int]$PersonaBytes = 0,
        [object[]]$Atoms = @(),
        [string[]]$TaskTags = @(),
        [string]$Project = 'global',
        [int]$BudgetAtomsBytes = 1536
    )
    $eligible = @()
    foreach ($atom in $Atoms) {
        if (@('active', 'user-accepted') -notcontains $atom['Status']) { continue }
        if ([int]$atom['Priority'] -lt 6) { continue }
        if ($atom['SupersededBy']) { continue }
        $scopeOk = ($atom['Scope'] -eq 'global') -or ($atom['Scope'] -eq "project:$Project")
        if (-not $scopeOk) { continue }
        $tags = @()
        if ($atom['Tags']) { $tags = @($atom['Tags']) }
        $tagHit = $false
        foreach ($t in $tags) { if ($TaskTags -contains $t) { $tagHit = $true; break } }
        $projectHit = ($atom['Scope'] -eq "project:$Project")
        if (-not ($tagHit -or $projectHit)) { continue }
        $eligible += $atom
    }
    $eligible = @($eligible | Sort-Object -Property @{ Expression = { [int]$_['Priority'] }; Descending = $true }, @{ Expression = { [double]$_['Confidence'] }; Descending = $true }, @{ Expression = { [string]$_['Name'] }; Descending = $false })
    $selected = @()
    $used = 0
    $over = $false
    foreach ($atom in $eligible) {
        $bytes = [int]$atom['Bytes']
        if (($used + $bytes) -le $BudgetAtomsBytes) {
            $selected += [string]$atom['Name']
            $used += $bytes
        }
        else {
            $over = $true
        }
    }
    return @{ Selected = $selected; TotalBytes = $used; PersonaBytes = $PersonaBytes; OverBudget = $over }
}

function Test-UamPrivacy {
    param(
        [Parameter(Mandatory)][string]$Text,
        [string[]]$Blacklist = @()
    )
    $rules = @(
        @{ Name = 'openai_key'; Pattern = 'sk-[A-Za-z0-9]{20,}' },
        @{ Name = 'github_key'; Pattern = 'gh[pousr]_[A-Za-z0-9]{20,}' },
        @{ Name = 'aws_key'; Pattern = 'AKIA[0-9A-Z]{16}' },
        @{ Name = 'private_key'; Pattern = '-----BEGIN [A-Z ]*PRIVATE KEY-----' },
        @{ Name = 'cn_mobile'; Pattern = '(?<!\d)1[3-9]\d{9}(?!\d)' },
        @{ Name = 'cn_id_card'; Pattern = '(?<!\d)\d{17}[\dXx](?!\d)' },
        @{ Name = 'home_abs_path'; Pattern = '(?i)([A-Za-z]:\\Users\\|/Users/|/home/)[^\\/\s]+' }
    )
    $hits = @()
    foreach ($rule in $rules) {
        if ($Text -match $rule.Pattern) { $hits += @{ Rule = $rule.Name; Snippet = $Matches[0] } }
    }
    foreach ($b in $Blacklist) {
        if ($b -and $Text.Contains($b)) { $hits += @{ Rule = 'blacklist'; Snippet = $b } }
    }
    return @{ Ok = ($hits.Count -eq 0); Hits = $hits }
}

function Merge-UamVersionEntry {
    param(
        [hashtable]$Current = @{},
        [hashtable]$Incoming = @{}
    )
    $merged = @{}
    foreach ($k in $Current.Keys) { $merged[$k] = $Current[$k] }
    foreach ($k in $Incoming.Keys) { $merged[$k] = $Incoming[$k] }
    foreach ($field in @('supersedes', 'superseded_by')) {
        $union = @()
        foreach ($source in @($Current, $Incoming)) {
            if ($source.ContainsKey($field) -and $source[$field]) {
                foreach ($item in @($source[$field])) {
                    if ($item -and ($union -notcontains $item)) { $union += $item }
                }
            }
        }
        $merged[$field] = @($union)
    }
    if ($Incoming.ContainsKey('deleted') -and $Incoming['deleted']) {
        $merged['deleted'] = $true
        $merged['is_latest'] = $false
    }
    elseif ($Incoming.ContainsKey('is_latest')) {
        $merged['is_latest'] = ([bool]$Current['is_latest']) -and ([bool]$Incoming['is_latest'])
    }
    elseif (-not $merged.ContainsKey('is_latest')) {
        $merged['is_latest'] = $true
    }
    $revOld = if ($Current.ContainsKey('revision')) { [int]$Current['revision'] } else { 0 }
    $revNew = if ($Incoming.ContainsKey('revision')) { [int]$Incoming['revision'] } else { 0 }
    $merged['revision'] = [Math]::Max($revOld, $revNew)
    return $merged
}

function New-UamEvent {
    param(
        [Parameter(Mandatory)][string]$Origin,
        [Parameter(Mandatory)][long]$Seq,
        [Parameter(Mandatory)][string]$Kind,
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][string]$Content,
        [hashtable]$Meta = @{}
    )
    return [ordered]@{
        origin  = $Origin
        seq     = $Seq
        ts      = [DateTime]::UtcNow.ToString('o')
        kind    = $Kind
        id      = $Id
        content = $Content
        meta    = $Meta
    }
}

function Get-UamSnapshotDecision {
    param(
        [Parameter(Mandatory)][int]$LogCount,
        [int]$Threshold = 400
    )
    return ($LogCount -ge $Threshold)
}
