# 实施计划 · HAgentMemory v0.1

按批次与 Gate 顺序推进，每批通过后才进入下一批。

| 批次 | 内容 | Gate | 状态 |
|---|---|---|---|
| 0 | 项目骨架、空模板、隔离公开仓库与私有记忆 | 目录齐全、模板无个人信息 | 通过 |
| 1 | `SKILL.md` 协议核心 | 双端可加载、MemoryRoot 唯一解析 | 通过 |
| 2 | 写入治理与版本演化 | 评分卡、inbox 隔离、版本链确定性单测全绿 | 通过 |
| 3 | Loadout 与项目隔离 | scope/visibility/projects/loadouts 规则落地 | 通过 |
| 4 | Git 无损同步层 | 双机双向同步 E2E 通过、快照折叠可判定 | 通过 |
| 5 | 安装器、体检、隐私门禁、迁移脚本 | 安装干跑、9 类体检 0 error、隐私门禁 0 命中 | 通过 |
| 6 | 单测、代码审查、git 初始化与提交 | 38/38 单测通过、E2E PASS、公开仓库无敏感信息 | 通过（提交 `d7e3158`） |

## 验证命令

```powershell
pwsh tests/run-tests.ps1
pwsh tests/sync-e2e.ps1
pwsh scripts/doctor.ps1
pwsh scripts/pre-push-check.ps1 -StrictPublic
pwsh scripts/install.ps1 -DryRun
```
