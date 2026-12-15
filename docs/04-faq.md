# FAQ / 踩坑记录

## 连不上设备

| 现象 | 原因 | 解决 |
|---|---|---|
| `adb devices` 空的 | 线是充电线、不是数据线 | 换线，优先原装 |
| 显示 `unauthorized` | 手机上没点"允许 USB 调试" | 拔插一次，弹窗出现时勾"一律允许" |
| 显示 `offline` | adb 服务状态坏了 | `adb kill-server` 再 `adb start-server` |
| 多台设备报错 | 连了不止一台 | 加 `-Serial <序列号>`，序列号见 `adb devices` |

Windows 上如果设备管理器里有黄色感叹号，先装对应厂商的 USB 驱动；华为/荣耀用 HiSuite，小米用 MiFlash 附带的驱动。

## 关掉的包怎么找回来

如果用的是本工具：

```powershell
pwsh ./scripts/opkit.ps1 restore           # 先看要回滚什么
pwsh ./scripts/opkit.ps1 restore -Execute  # 真执行
```

如果是别人给的命令、没有记录，手动一条：

```bash
adb shell pm enable <包名>                        # 禁用过的
adb shell cmd package install-existing <包名>     # 卸载过的（Android 8+）
adb shell pm install-existing <包名>              # 卸载过的（Android 7）
```

## 为什么 `pm enable` 报 "not installed for 0"

说明这个包是被 `uninstall --user 0` 卸掉的，不是被 `disable` 的。用 `install-existing`，而且注意：如果包在系统分区里已经被 OTA 删掉了，就真的回不来了，只能刷对应版本的完整包。

## 微信/银行/政务 App 打不开或一直闪退

两个常见原因：

1. **USB 调试开着**。不少金融类 App 会检测开发者选项和调试状态，直接拒绝运行。用完把开发者选项关掉。
2. **误关了下游依赖**。比如关了 WebView（本仓库黑名单里拦着）、关掉了的推送框架、关掉了的 `com.android.providers.*`。先 `restore` 回滚，再一条条对照。

## 关掉之后推送不来了

安卓推送是链式的：`App → 厂商推送 SDK → 系统推送服务 → 网络`。链上任何一环被禁都收不到。

- 华为/荣耀：`com.huawei.android.pushagent`、`com.huawei.android.hsf`（`risk:high`，别关）
- 小米：`com.xiaomi.xmsf`、`com.miui.systemAdSolution` 相关的推送通道
- 用 FCM 的 App：`com.google.android.gms`（关了就是全灭）

## 要不要关 GMS

看用途。**当服务器**：关，省电明显，反正你不看通知。**当备用机**：别关，Play 服务和一堆 App 有硬依赖，关完会出现各种莫名其妙的闪退。

## 重启之后"常驻模式"失效了

`dumpsys deviceidle disable` 是运行时状态，**重启一定失效**。`settings put` 那几项会保留。

解决办法二选一：

- 每次开机手动跑一次 `opkit.ps1 server -On -Execute`
- 用 Termux 的 `termux-boot` 插件在开机时执行脚本（需要装 `Termux:Boot` App 并授权）

## 长期插电会把电池充鼓吗

会，这是锂电池的物理特性，不是 ROM 的问题。两个缓解办法：

- MIUI / HyperOS：设置里打开「充电保护」（限制充到 80%）
- 其他 ROM：用一个能定时的智能插座，充到 80% 断电，掉到 40% 再充

另外别把手机塞在枕头底下、抽屉里跑——待机 30℃ 是正常，45℃ 以上就要考虑散热了。

## 为什么清单里有这个包，脚本却说"本机没有"

三个可能：

1. 包名写错了（最常见，本仓库的 `emui/safe` 就在实测中改过两条：`com.huawei.chr` 实际是 `com.huawei.android.chr`）
2. ROM 版本不同，包名有增删
3. 这个包已经被别的工具卸载了，默认的 `pm list packages` 看不到（`pm list packages -u` 才看得见）

用 `discover <关键词>` 确认真实包名，改清单即可。

## 能不能不用电脑、纯手机操作

可以，但要装 Shizuku（用无线调试授权），然后配合任意能执行 shell 的终端。代价是多一个 App、每次重启要手动启动一次 Shizuku。本仓库选择纯 adb 路线，换来的是"清单可审计、可进 CI、可批量"，适合一次处理多台旧机器。