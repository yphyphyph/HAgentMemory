#!/usr/bin/env pwsh
# HAgentMemory 私有 Git 无损同步层
# 用法：pwsh scripts/sync.ps1 -Action init|connect|sync|status|disconnect [-Repo <私有仓库>]
[CmdletBinding()]
param(
    [ValidateSet('init', 'connect', 'sync', 'status', 'disconnect')][string]$Action = 'sync',
    [string]$Repo = '',
    [string]$MemoryRoot = '',
    [string]$StateDir = (Join-Path $HOME '.hagentmemory')
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'UamCore.ps1')

$ProtocolVersion = '0.1.0'
$SchemaVersion = 1
$SnapshotThreshold = 400
$ConfigPath = Join-Path $StateDir 'config.json'
$OriginPath = Join-Path $StateDir 'origin'
$SyncDir = Join-Path $StateDir 'sync'

function Read-JsonFile([string]$Path, $Default = $null) {
    if (-not (Test-Path $Path)) { return $Default }
    $raw = Get-Content -LiteralPath $Path -Raw -Encoding utf8
    if ([string]::IsNullOrWhiteSpace($raw)) { return $Default }
    return $raw | ConvertFrom-Json -AsHashtable
}
function Write-JsonFile([string]$Path, $Data) {
    $dir = Split-Path $Path -Parent
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $json = $Data | ConvertTo-Json -Depth 12
    $tmp = "$Path.tmp"
    [System.IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}
function Get-LocalOrigin {
    New-Item -ItemType Directory -Path $StateDir -Force | Out-Null
    if (-not (Test-Path $OriginPath)) {
        $id = [guid]::NewGuid().ToString('N')
        [System.IO.File]::WriteAllText($OriginPath, $id, (New-Object System.Text.UTF8Encoding($false)))
    }
    return (Get-Content -LiteralPath $OriginPath -Raw).Trim()
}
function Get-RelativeMemoryPath([string]$Root, [string]$Full) {
    return [System.IO.Path]::GetRelativePath($Root, $Full).Replace('\', '/')
}
function Get-MemoryFiles([string]$Root) {
    if (-not (Test-Path $Root)) { return @() }
    return @(Get-ChildItem -LiteralPath $Root -Recurse -File -Filter '*.md' |
        Where-Object { $_.Name -notlike '_*' -and $_.FullName -notmatch '[\\/]conflicts[\\/]' } |
        Sort-Object FullName)
}
function Get-EventFiles {
    $logDir = Join-Path $SyncDir 'log'
    if (-not (Test-Path $logDir)) { return @() }
    return @(Get-ChildItem -LiteralPath $logDir -Recurse -File -Filter '*.json' | Sort-Object FullName)
}
function Get-LatestSnapshot {
    $snapDir = Join-Path $SyncDir 'snapshot'
    if (-not (Test-Path $snapDir)) { return $null }
    $files = @(Get-ChildItem -LiteralPath $snapDir -File -Filter 'state-*.json' | Sort-Object Name)
    if ($files.Count -eq 0) { return $null }
    return Read-JsonFile $files[-1].FullName
}
function Invoke-Git([string[]]$Arguments) {
    $out = & git -C $SyncDir @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) { throw "git $($Arguments -join ' ') 失败: $out" }
    return $out
}
function Commit-PendingChanges([string]$Message) {
    $targets = @('log', 'snapshot', 'manifest.json') | Where-Object { Test-Path (Join-Path $SyncDir $_) }
    if ($targets.Count -gt 0) { Invoke-Git (@('add') + @($targets)) | Out-Null }
    $st = & git -C $SyncDir status --porcelain
    if ($st) { Invoke-Git @('commit', '-m', $Message) | Out-Null }
}

$origin = Get-LocalOrigin
$config = Read-JsonFile $ConfigPath @{ origin = $origin; protocol_version = $ProtocolVersion; schema_version = $SchemaVersion; repo = '' }

switch ($Action) {
    'init' {
        $config['origin'] = $origin
        $config['protocol_version'] = $ProtocolVersion
        $config['schema_version'] = $SchemaVersion
        Write-JsonFile $ConfigPath $config
        Write-Output "origin=$origin"
        Write-Output "state_dir=$StateDir"
        Write-Output 'INIT OK'
        return
    }
    'connect' {
        if (-not $Repo) { throw 'connect 需要 -Repo <私有 Git 仓库地址>' }
        if (-not (Test-Path (Join-Path $SyncDir '.git'))) {
            New-Item -ItemType Directory -Path (Split-Path $SyncDir -Parent) -Force | Out-Null
            & git clone $Repo $SyncDir
            if ($LASTEXITCODE -ne 0) { throw "git clone 失败: $Repo" }
        }
        else {
            $current = (& git -C $SyncDir remote get-url origin 2>$null)
            if ($current -ne $Repo) { throw "同步目录已指向 $current，拒绝切换到 $Repo" }
        }
        $remoteMain = & git -C $SyncDir ls-remote --heads origin main
        if ($remoteMain) {
            Invoke-Git @('fetch', 'origin', 'main') | Out-Null
            Invoke-Git @('checkout', '-B', 'main', 'FETCH_HEAD') | Out-Null
        }
        else {
            Invoke-Git @('checkout', '-B', 'main') | Out-Null
        }
        $manifestPath = Join-Path $SyncDir 'manifest.json'
        $manifest = Read-JsonFile $manifestPath @{ protocol_version = $ProtocolVersion; schema_version = $SchemaVersion; devices = @() }
        if ([int]$manifest['schema_version'] -ne $SchemaVersion -or [string]$manifest['protocol_version'] -ne $ProtocolVersion) {
            throw "同步仓库协议版本不兼容：仓库=$($manifest['protocol_version'])/$($manifest['schema_version'])，本机=$ProtocolVersion/$SchemaVersion"
        }
        $devices = @($manifest['devices'])
        if ($devices -notcontains $origin) { $devices += $origin }
        $manifest['devices'] = $devices
        Write-JsonFile $manifestPath $manifest
        $config['repo'] = $Repo
        Write-JsonFile $ConfigPath $config
        Commit-PendingChanges "connect: origin=$origin"
        Write-Output "CONNECTED repo=$Repo origin=$origin"
        $Action = 'sync'
    }
    'disconnect' {
        $config['repo'] = ''
        Write-JsonFile $ConfigPath $config
        Write-Output 'DISCONNECTED（本地记忆与同步目录已保留）'
        return
    }
    'status' {
        Write-Output "origin=$origin"
        Write-Output "repo=$($config['repo'])"
        Write-Output "sync_dir=$SyncDir"
        Write-Output "events=$(@(Get-EventFiles).Count)"
        $snap = Get-LatestSnapshot
        Write-Output "snapshot=$($(if ($snap) { $snap['epoch'] } else { 'none' }))"
        return
    }
}

if (-not $config['repo']) { throw '尚未 connect 私有 Git 仓库' }
if (-not (Test-Path (Join-Path $SyncDir '.git'))) { throw "同步目录不存在或非 git 仓库：$SyncDir" }

$manifestPath = Join-Path $SyncDir 'manifest.json'
$manifest = Read-JsonFile $manifestPath @{ protocol_version = $ProtocolVersion; schema_version = $SchemaVersion; devices = @() }
if ([int]$manifest['schema_version'] -ne $SchemaVersion -or [string]$manifest['protocol_version'] -ne $ProtocolVersion) {
    throw '同步仓库版本不兼容，已停止同步'
}

# 1. 先提交本地未提交改动，再拉取远端（空仓库首次同步无远端分支，跳过）
Commit-PendingChanges "sync: origin=$origin"
$remoteHeads = & git -C $SyncDir ls-remote --heads origin
if ($remoteHeads) {
    Invoke-Git @('checkout', '-B', 'main') | Out-Null
    Invoke-Git @('pull', '--rebase', 'origin', 'main') | Out-Null
}

# 2. 读取本地真库当前文件，生成待提交事件
if (-not $MemoryRoot) {
    $skillDir = Split-Path $PSScriptRoot -Parent
    $resolved = Resolve-UamMemoryRoot -SkillDir $skillDir -EnvRoot $env:UAM_MEMORY_ROOT -Cwd (Get-Location).Path
    if (-not $resolved.Root) { throw "MemoryRoot 解析失败：$($resolved.Reason)" }
    $MemoryRoot = $resolved.Root
}
$snapshot = Get-LatestSnapshot
$state = @{}
if ($snapshot -and $snapshot['state']) {
    foreach ($k in $snapshot['state'].Keys) { $state[$k] = $snapshot['state'][$k] }
}
$baseSeq = @{}
if ($snapshot -and $snapshot['base']) {
    foreach ($k in $snapshot['base'].Keys) { $baseSeq[$k] = [long]$snapshot['base'][$k] }
}

# 3. 按 (origin, seq) 顺序回放全部日志（跳过已折叠进快照的前缀）
$allEvents = @()
foreach ($f in (Get-EventFiles)) {
    $ev = Read-JsonFile $f.FullName
    if (-not $ev) { continue }
    $evOrigin = [string]$ev['origin']
    $evSeq = [long]$ev['seq']
    if ($baseSeq.ContainsKey($evOrigin) -and $evSeq -le [long]$baseSeq[$evOrigin]) { continue }
    $allEvents += $ev
}
# 回放顺序按事件时间升序，同刻按 origin 与 seq 稳定排序；收敛规则由 Merge-UamVersionEntry 保证
$allEvents = @($allEvents | Sort-Object -Property @{ Expression = { [string]$_['ts'] }; Descending = $false }, @{ Expression = { [string]$_['origin'] }; Descending = $false }, @{ Expression = { [long]$_['seq'] }; Descending = $false })
foreach ($ev in $allEvents) {
    $key = [string]$ev['id']
    if (-not $key) { continue }
    $current = if ($state.ContainsKey($key)) { $state[$key] } else { @{} }
    $state[$key] = Merge-UamVersionEntry -Current $current -Incoming $ev
}

# 4. 对比本地真库与回放状态，追加本设备新事件
$logOriginDir = Join-Path $SyncDir 'log' $origin
New-Item -ItemType Directory -Path $logOriginDir -Force | Out-Null
$existingSeq = @(Get-ChildItem -LiteralPath $logOriginDir -File -Filter '*.json' | ForEach-Object { [long]([System.IO.Path]::GetFileNameWithoutExtension($_.Name)) })
$maxSeq = if ($existingSeq.Count -gt 0) { [long]($existingSeq | Measure-Object -Maximum).Maximum } else { [long]0 }
if ($baseSeq.ContainsKey($origin) -and [long]$baseSeq[$origin] -gt $maxSeq) { $maxSeq = [long]$baseSeq[$origin] }

$lastSyncPath = Join-Path $StateDir 'last-sync'
$lastSync = [datetime]::MinValue
if (Test-Path $lastSyncPath) {
    $parsedTime = [datetime]::MinValue
    if ([datetime]::TryParse((Get-Content -LiteralPath $lastSyncPath -Raw).Trim(), [ref]$parsedTime)) { $lastSync = $parsedTime.ToUniversalTime() }
}
$pushed = 0
foreach ($file in (Get-MemoryFiles $MemoryRoot)) {
    # 仅采集上次同步之后被本机修改的文件，避免把尚未被远端覆盖的旧内容误判为新修改
    if ($file.LastWriteTimeUtc -le $lastSync) { continue }
    $rel = Get-RelativeMemoryPath $MemoryRoot $file.FullName
    $content = Get-Content -LiteralPath $file.FullName -Raw -Encoding utf8
    $privacy = Test-UamPrivacy -Text $content -Blacklist @()
    if (-not $privacy.Ok) {
        $rules = ($privacy.Hits | ForEach-Object { $_['Rule'] }) -join ','
        throw "隐私门禁拦截 [$rel]，命中规则：$rules"
    }
    $existing = if ($state.ContainsKey($rel)) { $state[$rel] } else { $null }
    if ($existing -and $existing['content'] -eq $content) { continue }
    $maxSeq++
    $ev = New-UamEvent -Origin $origin -Seq $maxSeq -Kind 'upsert' -Id $rel -Content $content -Meta @{ path = $rel }
    Write-JsonFile (Join-Path $logOriginDir ("{0:D12}.json" -f [long]$maxSeq)) $ev
    $state[$rel] = Merge-UamVersionEntry -Current $(if ($existing) { $existing } else { @{} }) -Incoming $ev
    $pushed++
}

# 5. 按回放状态重建本地真库中当前可见条目
foreach ($key in $state.Keys) {
    $entry = $state[$key]
    $rel = if ($entry.ContainsKey('path')) { [string]$entry['path'] } else { [string]$key }
    if ($rel -notmatch '\.md$') { continue }
    $target = Join-Path $MemoryRoot ($rel.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
    $isLive = (-not $entry.ContainsKey('deleted') -or -not $entry['deleted']) -and (-not $entry.ContainsKey('is_latest') -or $entry['is_latest'])
    if ($isLive -and $entry.ContainsKey('content')) {
        New-Item -ItemType Directory -Path (Split-Path $target -Parent) -Force | Out-Null
        [System.IO.File]::WriteAllText($target, [string]$entry['content'], (New-Object System.Text.UTF8Encoding($false)))
    }
    elseif (Test-Path $target) {
        Remove-Item -LiteralPath $target -Force
    }
}

# 6. 快照折叠
$totalLogs = @(Get-EventFiles).Count
if (Get-UamSnapshotDecision -LogCount $totalLogs -Threshold $SnapshotThreshold) {
    $epoch = if ($snapshot) { [int]$snapshot['epoch'] + 1 } else { 1 }
    $newBase = @{}
    foreach ($o in $allEvents) {
        $oo = [string]$o['origin']
        $ss = [long]$o['seq']
        if (-not $newBase.ContainsKey($oo) -or $ss -gt [long]$newBase[$oo]) { $newBase[$oo] = $ss }
    }
    foreach ($o in $baseSeq.Keys) {
        if (-not $newBase.ContainsKey($o) -or [long]$baseSeq[$o] -gt [long]$newBase[$o]) { $newBase[$o] = [long]$baseSeq[$o] }
    }
    Write-JsonFile (Join-Path $SyncDir 'snapshot' ("state-{0:D4}.json" -f $epoch)) @{ epoch = $epoch; base = $newBase; state = $state }
    foreach ($f in (Get-EventFiles)) {
        $ev = Read-JsonFile $f.FullName
        if ($ev -and $baseSeq.ContainsKey([string]$ev['origin']) -and [long]$ev['seq'] -le [long]$baseSeq[[string]$ev['origin']]) {
            Remove-Item -LiteralPath $f.FullName -Force
        }
    }
}

# 7. 提交并推送
$devices = @($manifest['devices'])
if ($devices -notcontains $origin) { $devices += $origin }
$manifest['devices'] = $devices
Write-JsonFile $manifestPath $manifest
$addTargets = @('log', 'snapshot', 'manifest.json') | Where-Object { Test-Path (Join-Path $SyncDir $_) }
Invoke-Git (@('add') + @($addTargets)) | Out-Null
$status = & git -C $SyncDir status --porcelain
Invoke-Git @('branch', '-M', 'main') | Out-Null
if ($status) {
    Invoke-Git @('commit', '-m', "sync: origin=$origin") | Out-Null
}
$nowRemote = & git -C $SyncDir ls-remote --heads origin
if ($nowRemote) { Invoke-Git @('push', 'origin', 'main') | Out-Null }
else { Invoke-Git @('push', '-u', 'origin', 'main') | Out-Null }
[System.IO.File]::WriteAllText($lastSyncPath, [DateTime]::UtcNow.ToString('o'), (New-Object System.Text.UTF8Encoding($false)))
Write-Output "SYNC OK origin=$origin pushed=$pushed applied=$(@($allEvents).Count) memory_root=$MemoryRoot"
