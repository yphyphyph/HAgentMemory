# HAgentMemory

跨会话、跨 Agent、跨设备的本地共享记忆 Skill。零常驻服务、零账号、零向量库，纯 `SKILL.md` + Markdown 真库 + 私有 Git 变更日志同步。

借鉴三个开源项目的设计：`shared-agent-memory` 的通用 Skill 协议与并发写隔离、`TencentDB-Agent-Memory` 的 Loadout 装配与资产指针、`memhub` 的版本演化链与 Git 无损多端同步。

## 仓库边界（重要）

| 仓库 | 内容 | 可见性 |
|---|---|---|
| **本仓库（Skill 分发仓库）** | `SKILL.md`、空模板 `memory/`、脚本、单测、文档 | 可公开，供他人下载使用 |
| **私有记忆同步仓库** | `manifest.json`、`log/<origin>/<seq>.json`、`snapshot/` | 必须私有，存储个人记忆原文 |
| **本机真库** | `persona.md`、`atoms/`、`scenes/`、`projects/`、`loadouts/` | 仅存本机，通过 Junction 供各 Agent 读写 |

本仓库不包含任何真实个人记忆；安装后由用户自行填写或从旧工具迁移。

## 快速开始（Windows）

```powershell
# 1. 克隆本仓库
git clone <本仓库地址> HAgentMemory
cd HAgentMemory

# 2. 运行单测与体检
pwsh tests/run-tests.ps1
pwsh scripts/doctor.ps1

# 3. 安装到本机所有探测到的 Agent（先干跑确认目标）
pwsh scripts/install.ps1 -DryRun
pwsh scripts/install.ps1

# 4. 多 Agent 共享同一份真库（Windows Junction，无需管理员权限）
pwsh scripts/install.ps1 -Update -LinkMemory "<你的真库路径>"
```

支持自动发现的技能目录：WorkBuddy、OpenCode、Claude Code、Codex、Hermes、OpenClaw、Copilot CLI、通用 `~/.agents/skills/`，以及 `~/*/skills`、`~/.config/*/skills` 下的其他 Harness。

## 记忆库结构

```text
memory/
├── persona.md               L3 用户画像（建议 ≤ 3 KB 软阈值）
├── atoms/*.md               L1 原子记忆（一条一文件，含版本链接）
├── scenes/*.md              L2 场景块（复用经验）
├── projects/*.md            项目路由索引
├── loadouts/<agent>.md      Agent 装配清单
├── inbox/<agent>-<host>/    待晋升候选池
└── chat-log/*.md            L0 摘要与相对指针
```

MemoryRoot 解析顺序：`UAM_MEMORY_ROOT` 环境变量 > `SKILL.md` 同目录 `./memory`。禁止按当前工作目录解析。

## 跨设备无损切换（Git）

```powershell
# 第一台电脑
pwsh scripts/sync.ps1 -Action init
pwsh scripts/sync.ps1 -Action connect -Repo "<私有 Git 仓库地址>"

# 第二台电脑：安装本 Skill 后执行同一条命令，即可还原全部记忆
pwsh scripts/sync.ps1 -Action init
pwsh scripts/sync.ps1 -Action connect -Repo "<同一个私有 Git 仓库地址>"
```

同步原理：每台电脑持有唯一 `origin` UUID，只向 `log/<origin>/<seq>.json` 追加不可变变更事件；同步时先 `git pull --rebase`、按事件时间升序（同刻按 `(origin, seq)`）回放 `snapshot/` 与 `log/`、写回本地 Markdown 真库、再 `git push`。接收端零模型调用、不重算向量；日志累计 400 条后折叠为快照，仓库体积随活记忆而非写入次数增长。

## 命令速查

| 命令 | 用途 |
|---|---|
| `pwsh scripts/install.ps1 -DryRun` | 查看将被安装的 Agent 技能目录 |
| `pwsh scripts/install.ps1 -LinkMemory "<真库>"` | 多 Agent 指向同一真库 |
| `pwsh scripts/doctor.ps1 <真库>` | 9 类体检（容量/schema/双轴/新鲜度/版本链/隐私/预算） |
| `pwsh scripts/pre-push-check.ps1 -StrictPublic` | 推送前隐私门禁 |
| `pwsh scripts/sync.ps1 -Action status` | 查看同步状态 |
| `pwsh scripts/migrate-workbuddy.ps1` | 从 WorkBuddy 本地记忆与 OpenCode AGENTS.md 生成 inbox 候选 |

## 隐私与安全

- `<private>...</private>` 隐私标签内的内容不沉淀；整轮提问被标签包住时本轮不写入。
- 证件号、手机号、邮箱、账号凭据、密钥、机器绝对路径不入库；`pre-push-check.ps1` 做推送前拦截。
- 同步仓库必须私有；本机 `~/.hagentmemory/config.json` 与 `origin` 不进入仓库。
- 个人黑名单放 `scripts/blacklist.local`（已 gitignore），模板见 `scripts/blacklist.local.example`。

## 许可证

MIT，见 [LICENSE](./LICENSE)。
