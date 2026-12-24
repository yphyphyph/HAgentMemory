#!/usr/bin/env pwsh
# 双机 Git 无损同步端到端验收（临时目录，跑完即清理）
$ErrorActionPreference = 'Stop'
$SyncScript = Join-Path $PSScriptRoot '..' 'scripts' 'sync.ps1'
$Template = Join-Path $PSScriptRoot '..' 'memory'
$Root = Join-Path ([System.IO.Path]::GetTempPath()) ('uam-sync-' + [guid]::NewGuid().ToString('N').Substring(0, 8))

try {
    & git init --bare -q (Join-Path $Root 'remote.git')
    if ($LASTEXITCODE -ne 0) { throw 'git init --bare 失败' }

    $aMem = Join-Path $Root 'deviceA' 'memory'
    New-Item -ItemType Directory -Path (Join-Path $aMem 'atoms') -Force | Out-Null
    Copy-Item (Join-Path $Template 'persona.md') (Join-Path $aMem 'persona.md')
    Copy-Item (Join-Path $Template 'atoms' '_template.md') (Join-Path $aMem 'atoms' '_template.md')
    $atom = @'
---
id: preference-chinese-output
type: preference
priority: 9
confidence: 0.98
status: active
scope: global
visibility: personal
source: workbuddy@test
verified: 2026-12-24
tags: [沟通, 语言]
created: 2026-12-24
updated: 2026-12-24
---
使用中文沟通并回复。
'@
    [System.IO.File]::WriteAllText((Join-Path $aMem 'atoms' 'preference-chinese-output.md'), $atom, (New-Object System.Text.UTF8Encoding($false)))

    $aState = Join-Path $Root 'deviceA' 'state'
    $bState = Join-Path $Root 'deviceB' 'state'
    $bMem = Join-Path $Root 'deviceB' 'memory'
    New-Item -ItemType Directory -Path $bMem -Force | Out-Null
    $repo = Join-Path $Root 'remote.git'

    pwsh $SyncScript -Action init -StateDir $aState -MemoryRoot $aMem | Out-Null
    pwsh $SyncScript -Action connect -Repo $repo -StateDir $aState -MemoryRoot $aMem
    pwsh $SyncScript -Action init -StateDir $bState -MemoryRoot $bMem | Out-Null
    pwsh $SyncScript -Action connect -Repo $repo -StateDir $bState -MemoryRoot $bMem

    $aFile = Join-Path $aMem 'atoms' 'preference-chinese-output.md'
    $bFile = Join-Path $bMem 'atoms' 'preference-chinese-output.md'
    if (-not (Test-Path $bFile)) { throw '第二台电脑未还原原子记忆' }
    $equal = (Get-Content $aFile -Raw) -eq (Get-Content $bFile -Raw)
    Write-Output "RESTORE_EQUAL=$equal"
    Write-Output "DEVICE_B_FILES=$(@(Get-ChildItem $bMem -Recurse -File).Count)"
    if (-not $equal) { throw '双机还原内容不一致' }

    # 第二台电脑写入新记忆并回推，验证双向同步
    $bAtom = $atom -replace '使用中文沟通并回复。', '使用中文沟通并回复，输出结构化要点。'
    [System.IO.File]::WriteAllText($bFile, $bAtom, (New-Object System.Text.UTF8Encoding($false)))
    pwsh $SyncScript -Action sync -StateDir $bState -MemoryRoot $bMem
    pwsh $SyncScript -Action sync -StateDir $aState -MemoryRoot $aMem
    $roundTrip = (Get-Content $aFile -Raw) -eq $bAtom
    Write-Output "BIDIRECTIONAL_EQUAL=$roundTrip"
    if (-not $roundTrip) { throw '双向同步未收敛' }
    Write-Output 'SYNC E2E PASS'
}
finally {
    Remove-Item -Path $Root -Recurse -Force -ErrorAction SilentlyContinue
}
