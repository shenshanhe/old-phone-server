# 清单（profile）怎么写

`profiles/` 下的每个 `.txt` 就是一份清单，本质是"要处理的包 + 元信息"。没有数据库、没有配置解析器，一行一个包。

## 格式

```
包名  # 说明 | risk:low|medium|high | action:disable|uninstall
```

- 第一个空白前的部分是包名，必须精确（支持结尾 `*` 做前缀通配，如 `com.miui.*`）
- `#` 之后是注释，会显示在输出里
- `risk:` 决定门禁：`low` 直接执行，`medium` 直接执行但会提醒，`high` **必须加 `-Force`**
- `action:` 不写默认 `disable`；写 `uninstall` 还必须加 `-AllowUninstall`
- 以 `#` 开头的整行是注释，空行忽略

## 三档风险怎么分

| 等级 | 含义 | 例子 |
|---|---|---|
| `low` | 关掉不影响日常使用，最多少一个入口 | 广告服务、屏保、用户反馈 |
| `medium` | 关掉会让某个具体功能消失 | 应用商店不自动更新、投屏失效、云同步停 |
| `high` | 关掉可能影响通讯、支付、系统稳定性 | 推送框架、华为帐号、安全中心、相册 |

高风险项写成 `high` 不是"不许动"，是"别在第一次就动"。等你确认这台机器不需要那个功能，再加 `-Force`。

## 内置黑名单（写什么都拒绝）

`scripts/opkit.ps1` 里的 `$Denylist` 硬编码了一批包，命中直接拒绝，不给你后悔的机会：

- `com.android.systemui`、`com.android.settings` — 关了基本等于黑屏
- `com.android.phone`、`com.android.server.telecom` — 电话、紧急呼叫
- `com.android.providers.*` — 设置、媒体、下载、通讯录的数据层
- `com.android.webview`、`com.google.android.webview` — 一大堆 App 的内置网页会白屏
- `com.android.documentsui` — 文件选择器，关了所有"上传文件"都崩
- 各家桌面（launcher）、`packageinstaller`、`permissioncontroller`

想加自己的黑名单，改脚本里那个数组即可（不打算做成配置文件，越简单越不容易出事）。

## 给一台没被支持过的机型加清单

这是本仓库最欢迎的贡献方式。流程只有五步：

```powershell
# 1. 先看清这台机器上到底有什么
pwsh ./scripts/opkit.ps1 list -System

# 2. 按厂商关键词过滤一遍，比通读 300 个包快得多
pwsh ./scripts/opkit.ps1 discover samsung
pwsh ./scripts/opkit.ps1 discover oppo

# 3. 新建 profiles/samsung/safe.txt，从"确定没用"的开始写
#    每行都要写注释，写清楚"关了会怎样"，不要只写"广告"两个字

# 4. 先 dry-run，看有没有大量 MISS（说明包名对不上）
pwsh ./scripts/opkit.ps1 apply -Profile samsung/safe

# 5. 留基线 -> 小批量执行 -> 复测
pwsh ./scripts/opkit.ps1 snapshot -Tag before
pwsh ./scripts/opkit.ps1 apply -Profile samsung/safe -Execute
pwsh ./scripts/opkit.ps1 snapshot -Tag after
```

做完了把两个快照的数字贴进 PR 描述里，比"感觉变快了"有说服力一百倍。

## 一个原则

**清单里只放你能解释清楚的包。** 名字看不懂就去搜 `包名 + 是什么`，搜不到就别放进去。这份清单会被别人直接 `-Execute`，一个猜错的包就是别人的一次刷机。