---
name: hagentmemory
version: 0.1.0
description: 跨会话、跨 Agent、跨设备的本地共享记忆读写协议（Skill，兼容任何读取 SKILL.md 的 Agent，如 WorkBuddy / OpenCode / Claude Code / Codex / Cursor）。任务开始前按协议读取 persona 与命中任务的高优先原子记忆，对话中把稳定偏好、项目事实、处理方式与红线写入收件箱并按评分卡晋升，配合私有 Git 变更日志在设备间无损同步。任何任务开始、用户表达稳定偏好或约束、提及"记住""以后都这样""参考我的习惯"、或切换工具需要继承既有约束时，都应遵循本协议。
---

# Unified Agent Memory · 读写协议（v0.1）

本协议以纯 Markdown 文件实现，不依赖常驻服务、LLM 代理或向量库。多个 Agent 读取同一份 `SKILL.md`，读写同一份记忆库；用户只维护一份，所有 Agent 共享。

## 记忆库根目录（唯一权威解析规则，必须严格按序）

```text
MemoryRoot 解析顺序：
1. 环境变量 UAM_MEMORY_ROOT 已设置 → 使用该绝对路径
2. 否则 → 本 SKILL.md 文件所在目录下的 ./memory
```

禁止以当前工作目录（CWD）解析 MemoryRoot。禁止把 MemoryRoot 硬编码为机器绝对路径。解析结果不含 `persona.md` 时停下告知用户，禁止在项目目录新建影子记忆库。

本机多 Agent 共享采用 Windows Junction（安装器 `-LinkMemory` 一键完成），使各 Agent 技能目录下的 `memory/` 指向同一真库；跨设备采用私有 Git 变更日志同步（见「同步纪律」）。

```text
memory/
├── persona.md              —— L3 用户画像（跨领域高优先结论，建议 ≤ 3 KB）
├── atoms/*.md              —— L1 原子记忆（一条一文件，带 schema 与版本字段）
├── scenes/*.md             —— L2 场景块（按场景聚合的可复用经验）
├── projects/*.md           —— 项目路由索引（按工作目录匹配）
├── loadouts/*.md           —— Agent 装配清单（可见范围与优先场景）
├── inbox/<agent>-<host>/   —— 待晋升候选（每方只写自己的子目录）
└── chat-log/*.md           —— L0 一句话摘要与相对指针（不存原文）
```

## 省 Token 铁律

1. 原始聊天记录不进记忆库。`chat-log/` 只放一句话摘要与相对指针或「日期+主题」描述，禁止机器绝对路径。
2. 每次会话只读取 `persona.md` 与命中当前任务且 `priority >= 6` 的原子记忆。禁止自动通读 `atoms/`、`scenes/`、`inbox/`、`chat-log/` 全部文件。
3. `persona.md` 以 ≤ 3 KB 为建议基线（软阈值，超出只提醒、不阻断读取；明显超出时把细节下沉为原子记忆）。
4. `priority < 6` 的原子只列标题与 tags 进检索清单，命中任务时再单条读取。
5. `_` 前缀文件与整个 `inbox/` 属于模板或候选区，不是记忆，禁止注入上下文。
6. 单次会话命中原子注入总量目标 ≤ 1.5 KB。

## 开始任务前（必做，且克制）

1. 按解析规则定位 MemoryRoot，确认 `persona.md` 可读。
2. 读取 `persona.md`。
3. 列出 `atoms/` 的文件名、type 与 priority，只把命中当前任务且 `priority >= 6` 的原子纳入上下文。
4. 按当前工作目录匹配 `projects/*.md`；命中后读取对应项目索引并按需读取其场景块。
5. 读取 `loadouts/<当前 agent>.md`（存在时），确认本 Agent 的可见范围与优先装配的场景。

## 写入 schema

### L1 原子记忆 —— `memory/atoms/<kebab-name>.md`

```markdown
---
id: preference-chinese-output
type: preference | fact | handling | constraint
priority: 1-10
confidence: 0-1
status: candidate | active | user-accepted | superseded | archived
scope: global | project:<name>
visibility: personal | shared
source: <agent-slug>@<host>
verified: YYYY-MM-DD
supersedes: <id-list-optional>
superseded_by: <id-list-optional>
tags: [可选, 标签]
created: YYYY-MM-DD
updated: YYYY-MM-DD
---
一句话核心声明
可选：一两行补充、由来或示例
```

`priority` 控制注入，`confidence` 与 `status` 控制可信度，两者正交。`status: candidate` 为待确认候选；只有 `status: active` 或 `status: user-accepted` 且 `superseded_by` 为空的条目可作为当前结论注入；`superseded` 与 `archived` 仅保留历史，禁止作为当前结论注入。

### L2 场景块 —— `memory/scenes/<kebab-name>.md`

顶部 `summary:` 索引，正文含关键点、适用条件与关联原子 ID；可引用 Skill、文档或代码图谱入口指针，不搬运原文。

### L3 用户画像 —— `memory/persona.md`

只保留跨领域稳定结论，从原子记忆归纳而来，去重并保持精简。

## 写入纪律

1. 新信息先写入 `inbox/<agent-slug>-<host>/<YYYY-MM-DD>-<主题>.md`，禁止直接堆进 `persona.md`。
2. 评分卡（写入门控）：相关性、重要性、时效性、置信度、可行动性各 0–3 分。≥ 12 晋升 `atoms/`；7–11 只保留低优先摘要（`priority <= 5`，不主动注入）；< 7 丢弃或仅留外部索引。可行动性 < 2 的条目不入库。
3. 晋升条件：用户确认，或 2 次以上独立会话验证。晋升时填写 `id`、`source`、`verified`，并从 inbox 删除候选。
4. 版本演化：新结论覆盖旧结论时，旧条目 `status` 改为 `superseded` 并写 `superseded_by` 指向新 ID，新条目写 `supersedes` 指向旧 ID；删除记忆写 `status: archived` 并保留墓碑。禁止物理删除已被其他条目引用的历史版本。
5. 并发写隔离：每个 Agent 只写自己的 inbox 子目录；原子落盘使用「临时文件 → 改名覆盖」。修改其他 Agent 已写文件时，先读原文、保留双方版本、把合并建议写入自己的 inbox。
6. 晋升为单写者操作：固定顺序 `git pull --rebase → 晋升 → commit → push`。出现 `<<<<<<<` 冲突标记时，把双方原文移入 `inbox/<agent-slug>-<host>/conflicts/` 交由用户裁决，禁止自动合并 Markdown 正文，禁止把冲突标记留在 `atoms/` 或 `persona.md`。
7. 写入节制：由任务上下文自然确认的稳定信息直接沉淀；涉及越界敏感信息、改写既有记忆、归属不清、证据不足时先问用户。一次性请求不写入。
8. 新鲜度：`priority >= 6` 的条目应有 `verified`；超过 180 天未复核由体检脚本列为待复核。淘汰 `priority <= 4` 且超期条目时先询问用户，禁止静默删除。

## Loadout 与项目隔离

- `scope: global` 的条目对所有项目生效；`scope: project:<name>` 只对同名项目生效；项目名由 `projects/<name>.md` 索引与当前工作目录匹配确定。
- `visibility: personal` 为默认；`visibility: shared` 是显式共享动作，需用户明确要求。
- `loadouts/<agent>.md` 声明该 Agent 的可见范围与优先装配的场景块，示例字段：`scope: global`、`projects: [HSpace, HAgentMemory]`、`scenes: [scene-xxx]`。不同 Agent 可差异化装配，global 层共享。
- 场景块允许引用 Skill 路径、文档或代码图谱入口，只存指针不搬原文。

## 体检与压缩归并

- 归并触发条件：`persona.md` 接近或超过 3 KB、`atoms/` 达 80 条或出现同义条目、发现版本冲突或过期、单次会话新增 ≥ 3 条原子、某 Agent 的 inbox 积压超过 10 条。
- 归并动作：先 `git pull --rebase`，再执行晋升、去重合并、稳定偏好上提到 `persona.md`、过期项降级为 `priority <= 4` 或归档，最后 commit 与 push。
- 运行 `scripts/doctor.ps1 <真库路径>` 体检容量、schema、双轴一致、新鲜度、版本链、去重、inbox 积压与注入预算；`scripts/pre-push-check.ps1` 在推送前做隐私门禁。

## 隐私协议

1. `<private>...</private>`（隐私标签）包住的内容在写入记忆前剥离；标签外的文本照常处理。整条提问被隐私标签包住时，本轮不写入任何记忆。未闭合的隐私标签丢弃其后全部内容。
2. 证件号、银行卡号、完整手机号、邮箱、账号凭据、密钥、服务 IP、存储桶名、机器绝对路径不进记忆库。需要表达基础设施时只写抽象结论。
3. 同步仓库必须是私有仓库。`~/.hagentmemory/` 下的本机配置、`origin` 标识与 API 密钥不进入同步仓库。
4. 用户要求「忘掉 X」时：全库检索定位，删除或匿名化后在答复中列出改动文件；若记忆库是 git 仓库，同时说明历史提交中可能仍留有原文。

## 同步纪律

1. 每台设备持有唯一 `origin` UUID（存于 `~/.hagentmemory/origin`），只向同步仓库的 `log/<origin>/` 追加变更事件；同步执行 `git pull --rebase` 后 `git push`。
2. `manifest.json` 记录协议版本与 schema 版本；版本不兼容时停止同步并提示，禁止写入本地库。
3. 接收端按事件时间升序、同刻按 `(origin, seq)` 回放 `snapshot/` 与 `log/`，回放过程不调用任何模型。
4. 会话开始前同步一次，会话结束后同步一次；离线期间照常读写本地库，恢复连接后补同步。
5. 禁止在同步仓库中直接手改 Markdown 或 JSON 来修改记忆；修改在本机真库执行后由同步器生成新事件。

## 何时不需要用本协议

纯一次性任务且无可复用的偏好、事实、处理方式或红线时，只读、不写。
