#!/usr/bin/env pwsh
# HAgentMemory 确定性规则单测（零依赖，先红后绿）
# 用法：pwsh tests/run-tests.ps1
$ErrorActionPreference = 'Stop'
$Module = Join-Path $PSScriptRoot '..' 'scripts' 'lib' 'UamCore.ps1'
if (Test-Path $Module) { . $Module }

$script:Pass = 0
$script:Fail = 0
$script:Cases = @()

function Assert-Equal($Actual, $Expected, [string]$Name) {
    if ($Actual -eq $Expected) { $script:Pass++; $script:Cases += "PASS  $Name" }
    else { $script:Fail++; $script:Cases += "FAIL  $Name | expected=[$Expected] actual=[$Actual]" }
}
function Assert-True($Condition, [string]$Name) { Assert-Equal ([bool]$Condition) $true $Name }
function Assert-False($Condition, [string]$Name) { Assert-Equal ([bool]$Condition) $false $Name }
function Assert-Throws([scriptblock]$Block, [string]$Name) {
    try { & $Block; $script:Fail++; $script:Cases += "FAIL  $Name | expected exception" }
    catch { $script:Pass++; $script:Cases += "PASS  $Name" }
}

$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("uam-test-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
try {
    # 1. MemoryRoot 解析：环境变量优先，禁止 CWD 回退
    $skill = Join-Path $tmp 'skills' 'hagentmemory'
    $skillMem = Join-Path $skill 'memory'
    New-Item -ItemType Directory -Path $skillMem -Force | Out-Null
    Set-Content -Path (Join-Path $skillMem 'persona.md') -Value '# Persona' -Encoding utf8
    $envMem = Join-Path $tmp 'env-memory'
    New-Item -ItemType Directory -Path $envMem -Force | Out-Null
    Set-Content -Path (Join-Path $envMem 'persona.md') -Value '# Persona' -Encoding utf8

    $r1 = Resolve-UamMemoryRoot -SkillDir $skill -EnvRoot $envMem -Cwd $tmp
    Assert-Equal $r1.Root $envMem 'MemoryRoot 环境变量优先'
    $r2 = Resolve-UamMemoryRoot -SkillDir $skill -EnvRoot '' -Cwd $tmp
    Assert-Equal $r2.Root $skillMem 'MemoryRoot 回退到 SKILL.md 同级'
    $noPersona = Join-Path $tmp 'cwd-only'
    New-Item -ItemType Directory -Path $noPersona -Force | Out-Null
    Set-Content -Path (Join-Path $noPersona 'persona.md') -Value '# Persona' -Encoding utf8
    $badSkill = Join-Path $tmp 'empty-skill'
    New-Item -ItemType Directory -Path $badSkill -Force | Out-Null
    $r3 = Resolve-UamMemoryRoot -SkillDir $badSkill -EnvRoot '' -Cwd $noPersona
    Assert-Equal $r3.Root $null 'MemoryRoot 禁止 CWD 回退'
    Assert-Equal $r3.Reason 'cwd_forbidden' 'MemoryRoot 检出 CWD 影子库时给出明确原因'
    $emptyCwd = Join-Path $tmp 'empty-cwd'
    New-Item -ItemType Directory -Path $emptyCwd -Force | Out-Null
    $r4 = Resolve-UamMemoryRoot -SkillDir $badSkill -EnvRoot '' -Cwd $emptyCwd
    Assert-Equal $r4.Reason 'skill_memory_missing_persona' 'MemoryRoot 失败原因可判定'

    # 2. 五维评分卡（每维 0-3，满分 15）
    $s1 = Get-UamScore -Relevance 3 -Importance 3 -Timeliness 3 -Confidence 3 -Actionability 3
    Assert-Equal $s1.Total 15 '评分卡满分 15'
    Assert-Equal $s1.Decision 'promote' '评分卡 15 分晋升'
    $s2 = Get-UamScore -Relevance 2 -Importance 2 -Timeliness 2 -Confidence 2 -Actionability 2
    Assert-Equal $s2.Decision 'summary' '评分卡 10 分仅留摘要'
    $s3 = Get-UamScore -Relevance 1 -Importance 1 -Timeliness 1 -Confidence 1 -Actionability 2
    Assert-Equal $s3.Decision 'discard' '评分卡 6 分丢弃'
    $s4 = Get-UamScore -Relevance 3 -Importance 3 -Timeliness 3 -Confidence 3 -Actionability 1
    Assert-Equal $s4.Decision 'reject' '可行动性不足一票否决'
    Assert-Throws { Get-UamScore -Relevance 4 -Importance 3 -Timeliness 3 -Confidence 3 -Actionability 3 } '评分卡越界抛错'

    # 3. schema 校验
    $good = @"
---
id: preference-chinese-output
type: preference
priority: 9
confidence: 0.98
status: active
scope: global
visibility: personal
tags: [沟通, 语言]
created: 2026-12-24
updated: 2026-12-24
---
使用中文回复。
"@
    $v1 = Test-UamAtomSchema -Content $good
    Assert-True $v1.Ok 'schema 合法原子通过'
    $fm = Get-UamFrontmatter -Content $good
    Assert-Equal $fm['id'] 'preference-chinese-output' 'frontmatter id 解析'
    Assert-Equal $fm['priority'] '9' 'frontmatter priority 解析'
    $bad = $good -replace 'status: active', 'status: unknown' -replace 'priority: 9', 'priority: 11'
    $v2 = Test-UamAtomSchema -Content $bad
    Assert-False $v2.Ok 'schema 非法枚举与越界 priority 被拒绝'
    Assert-True ($v2.Errors.Count -ge 2) 'schema 同时报告两项错误'
    $noFm = Test-UamAtomSchema -Content '# 无 frontmatter'
    Assert-False $noFm.Ok 'schema 缺 frontmatter 被拒绝'

    # 4. 注入预算与门控
    $atoms = @(
        @{ Name = 'a1'; Priority = 9; Confidence = 0.95; Status = 'active'; Scope = 'global'; Visibility = 'personal'; Tags = @('输出'); Bytes = 500; SupersededBy = '' },
        @{ Name = 'a2'; Priority = 8; Confidence = 0.9; Status = 'user-accepted'; Scope = 'project:HSpace'; Visibility = 'personal'; Tags = @('前端'); Bytes = 600; SupersededBy = '' },
        @{ Name = 'a3'; Priority = 7; Confidence = 0.8; Status = 'active'; Scope = 'global'; Visibility = 'personal'; Tags = @('无关'); Bytes = 400; SupersededBy = '' },
        @{ Name = 'a4'; Priority = 10; Confidence = 0.9; Status = 'superseded'; Scope = 'global'; Visibility = 'personal'; Tags = @('输出'); Bytes = 100; SupersededBy = 'a1' },
        @{ Name = 'a5'; Priority = 5; Confidence = 0.9; Status = 'active'; Scope = 'global'; Visibility = 'personal'; Tags = @('输出'); Bytes = 100; SupersededBy = '' }
    )
    $plan = Get-UamInjectionPlan -PersonaBytes 1400 -Atoms $atoms -TaskTags @('输出') -Project 'HSpace' -BudgetAtomsBytes 1536
    Assert-Equal ($plan.Selected -join ',') 'a1,a2' '注入只选命中且高优先的当前版本'
    Assert-Equal $plan.TotalBytes 1100 '注入原子字节累计正确'
    $tight = Get-UamInjectionPlan -PersonaBytes 1400 -Atoms $atoms -TaskTags @('输出') -Project 'HSpace' -BudgetAtomsBytes 550
    Assert-Equal ($tight.Selected -join ',') 'a1' '注入预算截断生效'
    Assert-True $tight.OverBudget '预算截断标记可判定'

    # 5. 隐私扫描
    $p1 = Test-UamPrivacy -Text '联系我 13812345678 或 sk-abcdefghijklmnopqrstuvwxyz123456'
    Assert-False $p1.Ok '手机号与密钥命中'
    Assert-True ($p1.Hits.Count -ge 2) '隐私命中至少两条'
    $p2 = Test-UamPrivacy -Text '项目位于 C:\Users\Yph\Documents\demo'
    Assert-False $p2.Ok '家目录绝对路径命中'
    $p3 = Test-UamPrivacy -Text '偏好极简扁平布局，使用 Vue 3.5 + Vite 6' -Blacklist @('机密代号')
    Assert-True $p3.Ok '正常记忆无误报'
    $p4 = Test-UamPrivacy -Text '代号是机密代号' -Blacklist @('机密代号')
    Assert-False $p4.Ok '本地黑名单命中'

    # 6. 版本链合并（Git 同步回放）
    $cur = @{ id = 'm1'; content = '旧结论'; is_latest = $true; supersedes = @('m0'); superseded_by = @(); deleted = $false; revision = 1 }
    $inc = @{ id = 'm1'; content = '新结论'; is_latest = $false; supersedes = @('m1-other'); superseded_by = @('m2'); deleted = $false; revision = 2 }
    $merged = Merge-UamVersionEntry -Current $cur -Incoming $inc
    Assert-Equal $merged.is_latest $false 'is_latest 只能从真变假'
    Assert-Equal ($merged.supersedes -join ',') 'm0,m1-other' 'supersedes 取并集'
    Assert-Equal ($merged.superseded_by -join ',') 'm2' 'superseded_by 取并集'
    Assert-Equal $merged.content '新结论' '字段以新到版本为准'
    $rev = Merge-UamVersionEntry -Current $inc -Incoming $cur
    Assert-Equal $rev.is_latest $false '反序回放不得复活 is_latest'
    $tomb = Merge-UamVersionEntry -Current $cur -Incoming @{ id = 'm1'; deleted = $true; revision = 3 }
    Assert-True $tomb.deleted '删除墓碑生效'

    # 7. 变更事件与快照决策
    $ev = New-UamEvent -Origin 'device-a' -Seq 7 -Kind 'promote' -Id 'a1' -Content '正文' -Meta @{ priority = 9 }
    Assert-Equal $ev.origin 'device-a' '变更事件 origin 正确'
    Assert-Equal $ev.seq 7 '变更事件 seq 正确'
    Assert-Equal $ev.meta['priority'] 9 '变更事件 meta 正确'
    Assert-False (Get-UamSnapshotDecision -LogCount 399 -Threshold 400) '399 条日志不折叠'
    Assert-True (Get-UamSnapshotDecision -LogCount 400 -Threshold 400) '400 条日志触发折叠'

    # 8. 评分卡驱动的句子级判定（回归护城河）
    $scoreFromSchema = Get-UamScore -Relevance 3 -Importance 3 -Timeliness 3 -Confidence 3 -Actionability 2
    Assert-Equal $scoreFromSchema.Decision 'promote' '可行动性等于 2 且总分 14 可晋升'
}
finally {
    Remove-Item -Path $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

$script:Cases | ForEach-Object { Write-Output $_ }
Write-Output ("TOTAL={0} PASS={1} FAIL={2}" -f ($script:Pass + $script:Fail), $script:Pass, $script:Fail)
if ($script:Fail -gt 0) { exit 1 }
