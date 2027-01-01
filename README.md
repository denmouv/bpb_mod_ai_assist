---
title: AI 辅助
type: norm
updated: 2026-12-30
summary: 商店自动操作、战前摆放、宝石镶嵌、合成锁和权重管理
stale: false
---

# AI 辅助

在商店开启「自动」后，AI 会帮你购物、整理背包、镶嵌宝石、调整合成配方并开战。每轮结算后继续，整局结束时停止。房间模式在战前整盘核验后按下本地原版 Ready，等待房间开战；同一房间原生倒计时跨回合时沿用上回合自动开关。明确停止或离开房间不会再开启。

## 开始使用

1. 在游戏的 Mod 管理器里安装并启用「AI 辅助」，保存后重启游戏。
2. 在「AI 辅助」设置里按开局选择权重。收割者选「惊喜袋」时用默认的「3w局收割者随机开」，选「遗物箱」时用「收割者遗物箱开」。
3. 自己开始一局，进商店后点击左上角的「自动」。用「−」和「+」调整操作间隔，可选 0.1 至 10 秒。
4. 随时点击「停止」、在控制条外点击、按键或切出游戏即可接管。取消开战后，点击「自动」可重新开始。断线和生存模式的选择由你决定。

首次打开设置或开启自动时，请保持游戏运行并联网，等待组件准备完成。失败时可在设置页点击「重新准备」。

## 自动操作

- **进店整理**会收起物品和背包，拆下宝石并解除合成锁。商店效果物的开启与关闭使用普通编辑层；只有已有背包可合法承托时才开启，不会额外购买背包。在同一回合接管后再开启，已确认购物记录只重建推理上下文，不重新进店收包或执行旧交易。若记录不完整或玩家改盘，哪怕最终盘面恢复原样，也不把已观察到的人工操作忽略并复用旧历史，明确按实际状态续接；无法核验的历史不冒充已执行动作。
- **购物**包括购买、刷新、保留或取消保留、出售和交换。模型的商店关停只用于原目录真实商店效果来源（或本轮同一实物已确认开启的来源），普通背包和普通物品不参与逻辑关闭。原进店整理和战前全收属于执行层，不是这一模型动作。购物时背包和物品可分层摆放，看到物品暂时悬空属于正常情况。
- **战前摆放**会比较最多 10 个布局。白框表示概率至少 10% 的操作目标，浅金框表示落位。预览至少 3 秒后摆放。悬停「停止」可查看模拟胜率。
- **宝石镶嵌**只使用摆放后留在仓库里的宝石。已经单独放上盘面的宝石会留在原位。
- **合成配方**争用材料时，AI 会按需要锁定或解锁物品和宝石。例如，锁住扫把可以把磨刀石留给木剑。没有可行调整时保留原配方。

- **等待收纳**：模型选中开战但物品暂时不可收纳时，等待原版可操作后继续正常整盘 P3 战前摆放；超时或实物变化时停止，不保盘跳过摆放、不强制开战。
- **循环保护**：只有已完成原版操作才计入状态观察；若无实际变化，或同一经营状态第三次出现，停止自动而不重复交易或强制开战。只保留256个最近观察状态（旧记录淘汰），不是模型步数上限，连续不同合法状态不因此停止。鼠标悬停可区分开战候选是否存在、开战单项概率、选中动作组总概率和已确认步数。原旧模型动作组选择保持不变。

暂停时客户端保存本轮实际稳定状态、已确认操作和相邻的人工作用快照（冻结/刷新可识别，其余未知保真）；目前不宣称已恢复所有人工操作的完整模型历史。

如果自动意外停止，悬停「自动」查看原因。接管后请检查已完成的摆放、镶嵌和锁定。

## 管理权重

在 Mod 管理器中打开「AI 辅助」设置。点击「刷新天梯」重新获取官方发行与已审核天梯权重（旧服务仍兼容），也可用「导入权重」选择本机文件。下载或导入后，在「本地权重」点击「使用」，下次开启自动时生效。

本地列表中可逐项删除权重。删除正在使用的权重时，须确认「停用并删除」，停止自动并仅删除此权重；即使只剩这一份也可删除。失败时若已停用，剩余本地文件可重试删除。删除默认权重后，可明确点「恢复」取回，之后点击「使用」才重新启用。停用插件不会删除文件。要移除运行文件，请先停止自动，点击设置页的「清理组件」并确认。个人权重、设置和游戏存档会保留。

### Merchant operation checkpoint (isolated source qualification)
The original 1.5.2 transaction candidate is preserved. The versioned
execution-only merchant checkpoint binds literal original game event
sources and validates ordered completed operations and actual before/after
state. The active live receiver remains disabled until continuous source
authority, pooled ownership lifetimes, real native IPC and Windows integration
have been qualified. Unknown or same-frame ABA gaps cannot be replayed as
known history. This is not a new policy action or a published release.

### Ordered-event rejection and worker shutdown
The source-only checkpoint rejects mixed/unordered callback groups before
classifying any operation, including ABA plus a paid roll, and unrelated
pick plus purchase. Genuine special purchase and attached refresh remain
one operation. Complex programmatic/lifetime authority is not fabricated.
The existing worker launcher owns its exact successful PID until actual
child exit; a stop file is only a request. Fast restart waits asynchronously,
timeouts stop auto and retain the closing identity, and unintended child
exit stops the same auto session. No process is killed, no unknown PID is
adopted. Actual Linux Godot process and synthetic regression qualification
does not establish the reported Windows crash cause or full live readiness.
