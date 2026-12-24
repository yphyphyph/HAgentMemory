#!/usr/bin/env pwsh
# HAgentMemory 推送前隐私门禁
# 用法：pwsh scripts/pre-push-check.ps1 [-Path <目录>] [-StrictPublic]
[CmdletBinding()]
param(
    [string]$Path = '',
    [switch]$StrictPublic,
    [switch]$ScanAll
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib' 'UamCore.ps1')

if (-not $Path) { $Path = Split-Path $PSScriptRoot -Parent }
$blacklistPath = Join-Path $PSScriptRoot 'blacklist.local'
$blacklist = @()
if (Test-Path $blacklistPath) { $blacklist = @(Get-Content -LiteralPath $blacklistPath | Where-Object { $_.Trim() -and $_ -notmatch '^\s*#' }) }

# 默认只扫描记忆正文与同步日志；代码与测试样本中的规则字面量不构成隐私命中
if ($ScanAll) {
    $files = @(Get-ChildItem -LiteralPath $Path -Recurse -File |
        Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' -and $_.Extension -in @('.md', '.json', '.ps1', '.yaml', '.yml') })
}
else {
    $files = @()
    foreach ($sub in @('memory', 'log', 'snapshot')) {
        $dir = Join-Path $Path $sub
        if (Test-Path $dir) {
            $files += @(Get-ChildItem -LiteralPath $dir -Recurse -File |
                Where-Object { $_.Extension -in @('.md', '.json') })
        }
    }
}
$hits = 0
foreach ($f in $files) {
    $content = Get-Content -LiteralPath $f.FullName -Raw -Encoding utf8
    $r = Test-UamPrivacy -Text $content -Blacklist $blacklist
    if (-not $r.Ok) {
        foreach ($h in $r.Hits) {
            Write-Output "[ERROR] $($f.FullName) 命中规则 $($h['Rule'])：$($h['Snippet'])"
            $hits++
        }
    }
}
$gitAuthor = & git -C $Path config user.email 2>$null
if ($StrictPublic -and $gitAuthor -and $gitAuthor -notmatch 'noreply@|users\.noreply\.github\.com') {
    Write-Output "[WARN] 公开仓库 git 提交邮箱为个人地址：$gitAuthor"
}
Write-Output ("PRE-PUSH CHECK files={0} hits={1}" -f $files.Count, $hits)
if ($hits -gt 0) { exit 1 }
