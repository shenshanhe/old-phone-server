# old-phone-server

[English](README.md) | 简体中文

一个用 adb 管理旧安卓机的小工具。做的事很简单：把预装的广告、统计、云服务按清单关掉，以及在你关错的时候把它们装回来。

不用 root，不用解 bootloader。

![demo](assets/demo.gif)

上面这段是在荣耀 6X（Android 7.0）上真实跑的：快照、dry run、执行一条、回滚、再快照。已禁用包数 10 → 11 → 10。

## 为什么写这个

旧手机卡，多数时候不是 CPU 老了，是后台常年挂着一批预装服务。这些东西在设置里没有卸载入口，只能走 adb。

网上这类教程很多，但基本是单向的：给一串 `pm uninstall` 命令，跑完就没了。问题是我关错过东西，也见过有人把输入法关了，手机直接没法打字。想装回来得自己查包名、对系统版本，挺烦。

所以这个工具的重点其实在回滚，不在精简。每次改动都记进本机的 `state/applied-<序列号>.tsv`，`restore` 按记录反向执行，不用靠记忆。状态按设备序列号分开存，一台机器上回滚不会碰到另一台机器的记录。

## 用法

手机打开 USB 调试，电脑装好 Android platform-tools。

```powershell
pwsh ./scripts/opkit.ps1 check                              # 认设备，看机况
pwsh ./scripts/opkit.ps1 snapshot -Tag before               # 留个基线
pwsh ./scripts/opkit.ps1 apply -Profile aosp/safe           # 只打印，不改
pwsh ./scripts/opkit.ps1 apply -Profile aosp/safe -Execute  # 真执行
pwsh ./scripts/opkit.ps1 snapshot -Tag after                # 再测一次
pwsh ./scripts/opkit.ps1 restore -Execute                   # 不满意就还原
```

`apply` 不带 `-Execute` 永远是 dry run。这是故意的，因为第一次就把清单全跑一遍的人，大概率会关掉不该关的东西。

dry run 大概长这样，在荣耀 6X 上跑的：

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
| `discover <关键词>` | 按关键词找包名，换 ROM 后第一步 | 否 |
| `apply -Profile <清单> [-Execute]` | 按清单精简 | 是 |
| `restore [-Execute]` | 按本机的回滚记录还原 | 是 |
| `server -On\|-Off [-Execute]` | 服务器常驻设置 | 是 |
| `perf -On\|-Off [-Execute]` | 关/恢复系统动画 | 是 |

其他参数：`-Serial` 指定设备（连了多台时必填），`-Adb` 指定 adb 路径，`-Only` 只处理某个包，`-Force` 放行高风险项，`-AllowUninstall` 允许卸载而不是禁用。

## 清单

`profiles/` 下面按 ROM 分目录，一行一个包，后面用注释写清楚关了会怎样、风险几级：

```
com.miui.systemAdSolution   # 系统广告方案「智能服务」，锁屏/桌面广告 | risk:low
com.xiaomi.market           # 小米应用商店（关了就不自动更新 App）| risk:medium
com.huawei.hwid             # 华为帐号（关掉=掉云空间/查找手机）| risk:high
```

`risk:low` 直接执行，`medium` 照样执行但会提示，`high` 必须自己加 `-Force`。

另外两条硬拦：`systemui`、`settings`、`providers.*`、`webview`、`documentsui`、各家桌面这些写在清单里也不会执行；当前正在用的输入法同样会被拒绝。输入法那条不是预防性设计，是测试时真碰上了，见下面。

清单里写了但手机上不存在的包，会标 `MISS` 跳过。所以包名写错、或者换个 ROM，最坏情况是什么都没发生，不会把手机搞坏。

目前有 `aosp/safe`、`aosp/aggressive`、`miui/safe`、`miui/aggressive`、`emui/safe`、`server` 六份。

## 实测

两台机器，都是实机跑的。

**Redmi Note 10 Pro**（M2104K10AC，Android 13 / MIUI 14 `V14.0.7.0.TKPCNXM`，7.5G 内存，327 个包）

挑了 5 个 `risk:low` 项执行：广告方案、统计、用户反馈、小米音乐、小米视频。

| | 前 | 后 |
|---|---|---|
| 已禁用包数 | 7 | 12 |
| 可用内存 | 4303 MB | 4330 MB |

内存只涨了 27MB，基本是噪声，因为这五个包本来也没在跑。所以别拿内存当卖点，包数才是硬指标；内存要静置半小时才看得出来，方法写在 `docs/03-measure.md`。

这一轮踩出两个问题，都改了：

1. `miui/safe` 原有 23 条，其中只有 12 条在这台机器上存在。剩下 10 条是旧版本 MIUI 的包名（MSA、天气、便签、指南针、收音机那些，MIUI 14 上已经改名或者没了）。清单按真机重新对了一遍，过时的单独归到后面并标注了。
2. 这台手机的默认输入法是 `com.baidu.input_mi`，正躺在清单里。按原样执行就是键盘失灵。现在脚本会先读一遍默认输入法，命中就拒绝：

```
[FAIL] com.baidu.input_mi                    这是当前正在用的输入法，关了就没键盘
```

**荣耀 6X**（BLN-AL20，Android 7.0 / EMUI 5，3.7G 内存，133 个包）

拿屏保包完整走了一遍禁用和回滚：已禁用数 10 → 11 → 10，状态文件的写入和清理都正常。上面那个 GIF 就是这一轮。

## 没测过的

| | 状态 |
|---|---|
| Windows + PowerShell 7.6.4 | 跑过完整流程 |
| Windows + PowerShell 5.1 | 没跑过。脚本按 5.1 的语法写的，文件也存成 UTF-8 BOM，但手上没有 5.1 环境 |
| macOS / Linux（pwsh 7） | 没跑过，脚本只用 pwsh 自带的东西，理论上能直接跑 |
| 荣耀 6X / Android 7 / EMUI 5 | 跑过，`emui/safe` 25 条包名逐条对过 |
| Redmi Note 10 Pro / Android 13 / MIUI 14 | 跑过，`miui/safe` 按真机重写了 |
| 三星、OPPO、vivo、一加 | 没做。欢迎按 `docs/02-profiles.md` 补 |
| Termux 常驻 | 文档写了，没逐条试 |

没跑过的东西，这里不会写成"支持"。

## 无 root 改不了什么

- CPU 调度器、内核参数、`build.prop`，都要 root
- 系统分区里的包删不掉，只能对当前用户隐藏，系统升级后有一部分会回来
- 没有系统级的自启管理，只能靠禁包去断唤醒路径

`docs/01-why-no-root.md` 里写了每个手段的边界。

## 注意

先 `snapshot`，先 dry run，一次别超过十条。

推送框架、支付、相册、安全中心这几类别动，这是它们被标成 `risk:high` 的原因。输入法也别动，脚本会拦当前默认的那个，但换了输入法之后要再确认一次。

银行和政务类 App 会检测 USB 调试有没有开，用完记得关掉开发者选项。

出问题先 `restore -Execute`，实在不行再恢复出厂。

## 其他文档

- `docs/01-why-no-root.md` 无 root 能做什么、做不到什么
- `docs/02-profiles.md` 清单语法、风险分级、给自己的机型加清单
- `docs/03-measure.md` 怎么测（以及四个容易骗到自己的地方）
- `docs/04-faq.md` 连不上、装不回来、推送没了、电池会鼓
- `termux/setup.md` sshd、wake lock、外网访问

## 许可

MIT