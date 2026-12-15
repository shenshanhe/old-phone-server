# 变更记录

## v0.1 — 2026-12-15

首个可用版本。核心链路在一台真实设备（荣耀 6X / Android 7.0 / EMUI 5）上跑通。

**新增**

- `scripts/opkit.ps1`：单文件入口，覆盖 check / snapshot / list / discover / apply / restore / server / perf
- `profiles/`：`aosp/safe`、`aosp/aggressive`、`miui/safe`、`miui/aggressive`、`emui/safe`、`server` 六份清单
- 回滚机制：每次写操作记录到 `state/applied.tsv`，`restore` 反向执行并清理记录
- 基线快照：`reports/*.txt` + `reports/report.csv`，可直接用 Excel 出对比
- 三层门禁：内置黑名单（无条件拒绝）、`risk:high`（需 `-Force`）、`uninstall`（需 `-AllowUninstall`）
- 文档：原理与边界、清单语法、测量方法、FAQ、Termux 部署

**实测**

- 照片屏保禁用/回滚闭环：已禁用包数 `10 → 11 → 10`
- `emui/safe` 清单 25 条逐条核对，修正了两条错误包名（`com.huawei.chr` → `com.huawei.android.chr`，`com.huawei.UEInfoCheck` → `com.huawei.android.UEInfoCheck`）

**已知问题**

- PowerShell 5.1 未实测（脚本按 5.1 语法写，文件存为 UTF-8 BOM）
- macOS / Linux 未实测
- `dumpsys deviceidle disable` 重启后失效，需重跑 `server -On`