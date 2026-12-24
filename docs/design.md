# 设计文档 · HAgentMemory v0.1

## 目标

为本地多个 Agent（WorkBuddy、OpenCode、Claude Code、Codex 等）提供一份可共享、可版本演化、可跨设备无损切换的长期记忆，且保持零常驻服务、零账号、零向量库。

## 架构决策

| 决策 | 选择 | 理由 |
|---|---|---|
| 分发形态 | 标准 `SKILL.md` + Markdown 目录 | 任意读取 SKILL.md 的 Harness 均可加载，无平台锁定 |
| 本机共享 | Windows Junction（`-LinkMemory`） | 不依赖环境变量，GUI 启动的客户端同样生效；无需管理员权限 |
| 记忆分层 | L0 摘要 / L1 原子 / L2 场景 / L3 画像 | 控制注入体积，省 Token |
| 写入治理 | `inbox/<agent>-<host>/` + 五维评分卡 + 单写者晋升 | 从构造上避免多 Agent 并发写冲突与库膨胀 |
| 版本演化 | `supersedes` / `superseded_by` / `archived` 墓碑 | 新结论替代旧说法，保留历史链 |
| 跨设备同步 | 独立私有 Git 仓库 + `log/<origin>/<seq>.json` + `snapshot/` | 每台设备只追加自己的目录，rebase 零冲突；接收端零模型调用 |
| 规则实现 | PowerShell 纯函数 `UamCore.ps1` + 单测 | 规则判定确定性，不依赖运行时模型推断 |

## 仓库边界

- **公开分发仓库**：协议、空模板、脚本、测试、文档。不含真实个人记忆。
- **私有记忆同步仓库**：不可变变更事件、快照、清单。必须私有，含记忆原文。
- **本机真库**：Markdown 文件，由 Junction 暴露给各 Agent 技能目录。

## 关键流程

1. 任务前：MemoryRoot 解析 → `persona.md` → 命中高优先原子 → 项目路由与 Loadout 过滤。
2. 对话中：稳定信息写入 `inbox/<agent>-<host>/` → 评分卡 ≥12 且可行动性 ≥2 晋升 → 覆盖旧结论时建立版本链。
3. 同步：`git pull --rebase` → 回放远端日志 → 采集上次同步后本机修改 → 生成事件 → 重建本地真库 → `git push`；累计 400 条日志折叠为快照。

## 参考来源

- `Ruanzhou9/shared-agent-memory`：协议格式、MemoryRoot 解析、inbox 隔离、体检与隐私门禁。
- `TencentCloud/TencentDB-Agent-Memory`：Loadout 装配、可见性分级、资产指针化。
- `shibing624/memhub`：版本演化链、origin 隔离的 Git 变更日志同步、快照折叠、隐私标签。
