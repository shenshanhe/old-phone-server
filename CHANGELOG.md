# 变更记录

## v0.1.1 — 2026-12-16

- 回滚状态按设备序列号分文件：`state/applied-<序列号>.tsv`、`state/restored-<序列号>.tsv`。之前在荣耀上 `restore` 会把 Redmi 的记录也拿去还原，报 Unknown package，现在两台各看各的
- 新增 `assets/demo.gif`：荣耀 6X 上的真实输出（快照 → dry run → 执行 → 回滚 → 再快照），README 首屏引用
- README 拆成英文默认（`README.md`）+ 中文版（`README.zh-CN.md`），顶部互相链接
- 回滚完成提示从 "applied.tsv 已清空" 改为 "回滚记录已清空"

## v0.1 — 2026-12-15

首个可用版本。核心链路在一台真实设备（荣耀 6X / Android 7.0 / EMUI 5）上跑通。

**新增**

- `scripts/opkit.ps1`：单文件入口，覆盖 check / snapshot / list / discover / apply / restore / server / perf
- `profiles/`：`aosp/safe`、`aosp/aggressive`、`miui/safe`、`miui/aggressive`、`emui/safe`、`server` 六份清单
- 回滚机制：每次写操作记录到 `state/applied.tsv`，`restore` 反向执行并清理记录
- 基线快照：`reports/*.txt` + `reports/report.csv`，可直接用 Excel 出对比
- 三层门禁：内置黑名单（无条件拒绝）、`risk:high`（需 `-Force`）、`uninstall`（需 `-AllowUninstall`）
- 输入法防护：读取当前默认输入法，命中即拒绝（关了等于没键盘）
- 文档：原理与边界、清单语法、测量方法、FAQ、Termux 部署

**实测**

- 荣耀 6X / Android 7.0：照片屏保禁用/回滚闭环，已禁用包数 `10 → 11 → 10`；`emui/safe` 25 条包名逐条核对全命中
- Redmi Note 10 Pro / Android 13 / MIUI 14：执行 5 个 `risk:low` 项，已禁用包数 `7 → 12`
- `miui/safe` 按真机重写：23 条中原有 10 条是旧版包名（MSA、天气、便签、指南针、收音机等 MIUI 14 已移除），已单独分组标注
- 输入法防护由实测触发：Redmi 的默认输入法正是清单里的 `com.baidu.input_mi`

**已知问题**

- PowerShell 5.1 未实测（脚本按 5.1 语法写，文件存为 UTF-8 BOM）
- macOS / Linux 未实测
- `dumpsys deviceidle disable` 重启后失效，需重跑 `server -On`