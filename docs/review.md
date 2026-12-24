# 代码审查报告 · HAgentMemory v0.1

按 Critical（阻塞）/ Major / Minor 分级，记录审查中发现并修复的问题。

## Critical（已修复）

1. **C1 `sync.ps1` 在首次同步时 `git add snapshot` 失败**：空仓库尚无 `snapshot/` 目录，git 报 pathspec 错误。修复为只添加实际存在的 `log`、`snapshot`、`manifest.json`。
2. **C2 空仓库首次 `connect` 后 `git pull --rebase origin HEAD` 失败**：远端无 HEAD。修复为检测 `ls-remote --heads origin`，空仓库跳过拉取，并统一使用 `main` 分支。
3. **C3 双向同步回放顺序导致旧内容覆盖新内容**：原先按 origin 字典序回放，且步骤 2 将尚未被远端覆盖的本地旧内容误判为新修改。修复为按事件时间 `ts` 升序回放，并记录 `last-sync` 基线，仅采集上次同步后被本机修改的文件。

## Major（已修复）

4. **M1 `sync.ps1` 事件序号格式化异常**：`Measure-Object -Maximum` 返回 double，`{0:D12}` 对 double 抛「Format specifier was invalid」。修复为强制 `[long]`。
5. **M2 `pre-push-check.ps1` 对代码与测试样本产生假阳性**：规则字面量与测试样本被误报为隐私命中。修复为默认只扫描 `memory/`、`log/`、`snapshot/` 中的记忆正文与同步日志，另提供 `-ScanAll`。

## Minor（已记录）

6. **m1 `install.ps1` 自动发现可能命中无关 `*/skills` 目录**：干跑探测到 11 个目标，其中包含部分第三方工具目录。提供 `-Only workbuddy,opencode` 收敛安装范围。

## 最终验证结果

- 单测：`TOTAL=38 PASS=38 FAIL=0`
- 双机 Git 同步 E2E：`RESTORE_EQUAL=True`、`BIDIRECTIONAL_EQUAL=True`、`SYNC E2E PASS`
- 模板库体检：`errors=0 warnings=0`
- 隐私门禁：`hits=0`
