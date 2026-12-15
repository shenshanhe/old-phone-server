# old-phone-server · 旧手机复活计划

> 把吃灰的旧安卓机，在不 Root 的前提下变成 24 小时在线的家用小服务器。
> 一条命令精简，一条命令回滚，每一步都有数字可查。

**v0.1 开发版** · 核心链路已在真机跑通（荣耀 6X / Android 7.0）：禁用 `10 → 11`，回滚 `11 → 10`。

大多数"旧手机变服务器"教程卡在同一个地方：让你 `pm uninstall` 一堆包，但**没告诉你怎么装回来**。这个仓库把回滚当成第一优先级——每次改动都写进 `state/applied.tsv`，一条 `restore` 全部还原。

## 它解决什么

1. 旧手机卡，不是因为 CPU 老了，是因为预装广告、统计、云服务在后台常驻。
2. 网上精简教程只教删，不教还原，一步错就得刷机。
3. 想让它 7×24 挂着，却总在休眠、自动更新、后台被杀上翻车。

对应三个命令：`apply` 精简、`restore` 回滚、`server` 常驻。

## 30 秒开始

```powershell
# 前置：手机开「USB 调试」，电脑装 Android platform-tools
pwsh ./scripts/opkit.ps1 check                              # 认设备、看机况
pwsh ./scripts/opkit.ps1 snapshot -Tag before               # 留基线
pwsh ./scripts/opkit.ps1 apply -Profile aosp/safe           # 默认 dry-run，只看不动
pwsh ./scripts/opkit.ps1 apply -Profile aosp/safe -Execute  # 真执行
pwsh ./scripts/opkit.ps1 snapshot -Tag after                # 复测，对比数字
pwsh ./scripts/opkit.ps1 restore -Execute                   # 不满意，一键还原
```

`apply` 不加 `-Execute` 永远是 dry-run。这是故意的。

真实输出长这样（荣耀 6X，dry-run 阶段）：

```
== 清单 emui/safe  ->  25 条 ==
  [SKIP] DRY-RUN：只打印，不改手机。确认无误后加 -Execute。
  [PLAN] com.huawei.appmarket                         pm disable-user --user 0 com.huawei.appmarket
  [PLAN] com.huawei.indexsearch                       pm disable-user --user 0 com.huawei.indexsearch
  ...
  [SKIP] com.huawei.hwid                              risk:high，需加 -Force
  [SKIP] com.huawei.android.hwouc                     risk:high，需加 -Force

== 结果 ==
  执行=20  跳过=5  黑名单=0  本机无此包=0
```

## 命令

| 命令 | 作用 | 会不会改手机 |
|---|---|---|
| `check` | 环境与设备自检 | 否 |
| `snapshot [-Tag 名字]` | 内存/存储/电池/包数快照，写 `reports/` | 否 |
| `list [-User\|-System]` | 列出包 | 否 |
| `discover <关键词>` | 按关键词找包名（换 ROM 后第一步） | 否 |
| `apply -Profile <清单> [-Execute]` | 按清单精简 | 是 |
| `restore [-Execute]` | 按记录回滚 | 是 |
| `server -On\|-Off [-Execute]` | 服务器常驻设置 | 是 |
| `perf -On\|-Off [-Execute]` | 关闭/恢复系统动画 | 是 |

通用参数：`-Serial`（多设备时指定）、`-Adb`（adb 路径）、`-Only`（只处理某个包）、`-Force`（放行 `risk:high`）、`-AllowUninstall`（允许卸载而非禁用）。

## 精简清单

`profiles/` 按 ROM 分目录，一行一个包，行尾注释写清楚"关了什么后果、风险几级"：

```
com.miui.msa.global    # MSA 广告服务 | risk:low
com.xiaomi.market      # 小米应用商店（关了就不自动更新）| risk:medium
com.huawei.hwid        # 华为帐号（关掉=掉云空间/查找手机）| risk:high
```

风险门禁：`low` 直接执行，`medium` 执行但提示，`high` **必须加 `-Force`**。

内置黑名单（`systemui`、`settings`、`providers.*`、`webview`、`documentsui`、各家桌面）**无论怎么写都拒绝执行**，不给你后悔的机会。清单里不存在的包会被标 `MISS` 跳过，所以换个 ROM 也不会炸。

已有清单：`aosp/safe`、`aosp/aggressive`、`miui/safe`、`miui/aggressive`、`emui/safe`、`server`。

## 实测记录

测试机：荣耀 6X（BLN-AL20）· Android 7.0 / SDK 24 · EMUI 5 · 3.7GB RAM · 25GB 存储

| 指标 | 精简前 | 说明 |
|---|---|---|
| 可用内存 | 2810 MB / 3730 MB | `snapshot` 抓取 |
| 存储占用 | 2.5G / 25G（11%） | 133 个包，其中 10 个已禁用 |
| 电池 | 100% / 28℃ | 插电状态 |

**完整读写闭环验证**（照片屏保 `com.android.dreams.phototable`）：

| 步骤 | 命令 | 已禁用包数 |
|---|---|---|
| 基线 | `pm list packages -d` | 10 |
| 禁用 | `apply -Only ... -Execute` | 11 ✓ |
| 回滚 | `restore -Execute` | 10 ✓ |

测量方法见 [`docs/03-measure.md`](docs/03-measure.md)，别只信"感觉变快了"。

## 无 Root 的硬边界

- 改不了 CPU 调度器、内核参数、`build.prop`
- 删不掉系统分区里的包，只能"对当前用户隐藏"（OTA 后部分会回来）
- 没有系统级自启管理，只能靠禁包切断唤醒路径
- 具体原理和每个手段的适用边界见 [`docs/01-why-no-root.md`](docs/01-why-no-root.md)

## 已验证 / 未验证

| 项目 | 状态 |
|---|---|
| Windows 11 + PowerShell 7.6.4 | ✅ 已实测（check / snapshot / list / discover / apply / restore 全链路） |
| Windows + PowerShell 5.1 | ⚠️ 未实测。脚本按 5.1 语法编写、文件存为 UTF-8 BOM，但没有 5.1 环境验证 |
| macOS / Linux（pwsh 7） | ⚠️ 未实测。脚本只用 pwsh 内置命令，理论上可直接跑 |
| 荣耀 6X / Android 7.0 / EMUI 5 | ✅ 已实测（`emui/safe` 清单包名逐条核对过） |
| MIUI 14 / Android 13 | ⚠️ 清单按常见包名编写，未在真机核对 |
| Termux 常驻方案 | ⚠️ 文档已写，未逐条实测 |

**没测过的，不写"支持"。** 这张表会随 issue 更新。

## 和现成工具比

| | 一句话 | 缺什么 |
|---|---|---|
| 网上的"一键精简脚本" | 直接批量删 | 没有回滚记录，删完就没了 |
| ADB AppControl（Windows GUI） | 功能全、可视化 | 闭源 GUI，清单不可审计、不好进脚本 |
| Shizuku | 手机上跑，能给 App 授权 | 得再装一个 App，且要每次手动启动 |
| 本仓库 | 命令行 + 纯文本清单 + 状态文件回滚 | 没有 GUI，第一次用要读 README |

## 目录

```
old-phone-server/
├─ scripts/opkit.ps1      唯一入口，PowerShell 7 / 5.1 均可
├─ profiles/
│  ├─ aosp/               原生安卓  safe / aggressive
│  ├─ miui/               MIUI / HyperOS
│  ├─ emui/safe.txt       EMUI / HarmonyOS
│  └─ server.txt          服务器模式额外要关的
├─ docs/                  原理、清单语法、测量方法、FAQ
├─ termux/setup.md        sshd / wake-lock / 内网穿透
├─ reports/               snapshot 输出（已 gitignore）
└─ state/                 回滚记录（已 gitignore）
```

## 安全提示

- 先 `snapshot`，先 dry-run，一次只改一小批（5~8 条）。
- 别关推送框架、支付、相册、安全中心——那是 `risk:high` 的原因。
- 银行/政务类 App 会检测"USB 调试已开启"，用完把调试关掉。
- 出问题先 `restore -Execute`；真不行再恢复出厂。

## 参与

最欢迎的贡献方式是**给你的机型补一份清单**：`list -System` → `discover <厂商名>` → 新建 `profiles/<rom>/safe.txt` → dry-run 确认没有大量 `MISS` → PR 时贴上改前改后的 `snapshot` 数字。

## License

MIT