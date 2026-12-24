# 候选收件箱

每个 Agent 只写 `inbox/<agent-slug>-<host>/<YYYY-MM-DD>-<主题>.md`，代号带主机后缀避免多机撞车。晋升为原子记忆后删除对应候选文件；冲突原文放入 `inbox/<agent-slug>-<host>/conflicts/`。
