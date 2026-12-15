# 为什么不 Root：无 Root 能做什么、做不到什么

Root 这件事在老机器上性价比越来越低：解 BL 锁会清数据、很多银行/支付/政务 App 会直接拒绝运行、OTA 要重刷、砖了不一定救得回来。而这台机器你要的是"能跑、能睡、能连"，不是"系统由我改"。

## 无 Root 能做三件事，够用了

| 手段 | 命令 | 效果 |
|---|---|---|
| 对当前用户禁用 | `pm disable-user --user 0 <包>` | 包还在系统分区，但对用户 0 完全不起作用，后台服务不再启动 |
| 对当前用户卸载 | `pm uninstall -k --user 0 <包>` | 更彻底，`-k` 保留数据；可用 `cmd package install-existing <包>` 装回 |
| 改系统设置项 | `settings put global/system/secure <键> <值>` | 动画、休眠、Wi-Fi 策略、自动对时都在这一层 |

这三件事**都不需要 Root，只需要 USB 调试**。它们覆盖了旧手机 90% 的"卡、耗电、后台乱跑"问题，因为问题来源就是那些常驻的广告/统计/云服务包。

## 做不到的（别信那些"免 Root 深度优化"教程）

- **改不了内核**：CPU 调度器（governor）、IO 调度、GPU 频率上限，全部要 Root 或自定义内核。
- **改不了 build.prop / 系统分区文件**：只能"对用户隐藏"，不能真删，OTA 之后还会回来。
- **改不了开机自启**：第三方 App 的自启动只能靠禁用包、切断唤醒路径来间接压制，没有系统级的自启管理。
- **改不了内存管理参数**：`lowmemorykiller`、`zram` 的阈值都在内核里。
- **"冻结"不是真的冻结**：`pm disable` 之后包解压出的 dex/oat 还占着存储，想真省空间只能卸载。

## 为什么默认"禁用"而不是"卸载"

`disable` 只需要 `pm enable` 就回来了，一行命令、秒级、不依赖系统版本。`uninstall --user 0` 的回滚依赖 `cmd package install-existing`，这个命令在 Android 7 上叫 `pm install-existing`（本仓库脚本做了 fallback），而且如果这个包在系统分区被 OTA 删除过，就真的装不回来了。

**先禁用。确认一个月没影响，再考虑卸载。**

## OTA 之后会怎样

- 被 `disable` 的包：升级后一般仍保持禁用，但个别 ROM 会重置。
- 被 `--user 0` 卸载的包：**大多数 OTA 会恢复**，尤其是系统分区的关键包。
- 结论：每次系统升级后，重跑一次 `apply` + `snapshot -Tag after-ota`，对比一下数字就行。

## 一个容易忽略的细节

`pm list packages` 列的是"用户可见"的包。有些系统包在 `-s`（system）里有、在默认列表里没有，说明已经被卸载（对用户 0）。判断"到底还在不在"，用：

```bash
adb shell pm list packages -u      # 包含已卸载的
adb shell pm list packages -d      # 只看已禁用的
```