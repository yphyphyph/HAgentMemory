# Changelog

## 0.1.0 (2026-12-24)

- 建立 `SKILL.md` 通用共享记忆协议：MemoryRoot 唯一解析、L0–L3 分层、双轴模型、五维评分卡、inbox 并发写隔离、版本演化链、Loadout 与项目隔离、隐私协议、跨设备同步纪律。
- 新增纯函数核心 `scripts/lib/UamCore.ps1`，覆盖 MemoryRoot 解析、frontmatter/schema 校验、评分卡、注入预算、隐私扫描、版本合并、变更事件与快照决策；配套 38 项单测。
- 新增 `scripts/install.ps1`（自动发现 + Windows Junction 共享）、`scripts/sync.ps1`（私有 Git 变更日志同步与快照折叠）、`scripts/doctor.ps1`（9 类体检）、`scripts/pre-push-check.ps1`（隐私门禁）、`scripts/migrate-workbuddy.ps1`（幂等存量迁移）。
- 公开分发仓库与私有记忆同步仓库分离，仓库内仅含空模板。
