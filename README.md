# old-phone-server

English | [简体中文](README.zh-CN.md)

A small adb toolkit for old Android phones. It disables the preinstalled ad, analytics and cloud services listed in a profile, and can put them back when you disable the wrong one.

No root. No unlocked bootloader.

![demo](assets/demo.gif)

That GIF is a real run on an Honor 6X (Android 7.0): snapshot, dry run, apply one package, restore, snapshot again. The disabled package count goes 10 → 11 → 10.

## Why

Old phones are slow mostly because of background bloatware, not because the CPU got old. Most of these apps have no uninstall button in Settings, so adb is the only way in.

There are plenty of guides that hand you a list of `pm uninstall` commands. The problem is they stop there. I've disabled things I shouldn't have, and I've seen a guide disable the phone's only keyboard. Getting things back means digging for the package name and matching it against your ROM version, which is tedious.

So the main feature here is rollback, not debloating. Every change is written to `state/applied-<serial>.tsv` (one file per device, keyed by serial number), and `restore` runs the records in reverse. Restoring one phone never touches another phone's records.

## Quick start

Enable USB debugging on the phone, install Android platform-tools on the PC.

```powershell
pwsh ./scripts/opkit.ps1 check                              # detect device, show specs
pwsh ./scripts/opkit.ps1 snapshot -Tag before                # baseline
pwsh ./scripts/opkit.ps1 apply -Profile aosp/safe            # dry run, changes nothing
pwsh ./scripts/opkit.ps1 apply -Profile aosp/safe -Execute   # for real
pwsh ./scripts/opkit.ps1 snapshot -Tag after                 # measure again
pwsh ./scripts/opkit.ps1 restore -Execute                    # undo
```

`apply` without `-Execute` is always a dry run. That's on purpose: people who run a whole profile on the first try are the ones who end up disabling something they need.

A dry run on an Honor 6X looks like this:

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

(The script's console output is in Chinese for now. The `[OK]` / `[SKIP]` / `[PLAN]` / `[FAIL]` tags and the count lines are in English.)

## Commands

| Command | What it does | Writes to device |
|---|---|---|
| `check` | Environment and device self-test | No |
| `snapshot [-Tag name]` | Memory / storage / battery / package counts → `reports/` | No |
| `list [-User\|-System]` | List packages | No |
| `discover <keyword>` | Find package names on your ROM | No |
| `apply -Profile <name> [-Execute]` | Debloat by profile | Yes |
| `restore [-Execute]` | Roll back from this device's state file | Yes |
| `server -On\|-Off [-Execute]` | 24/7 server settings | Yes |
| `perf -On\|-Off [-Execute]` | Toggle system animations | Yes |

Other flags: `-Serial` picks a device (required when more than one is connected), `-Adb` sets the adb path, `-Only <pkg>` handles a single package, `-Force` allows `risk:high` entries, `-AllowUninstall` allows uninstalling instead of disabling.

## Profiles

`profiles/` is split by ROM. One package per line, with a comment on what breaks and a risk tier:

```
com.miui.systemAdSolution   # 系统广告方案「智能服务」，锁屏/桌面广告 | risk:low
com.xiaomi.market           # 小米应用商店（关了就不自动更新 App）| risk:medium
com.huawei.hwid             # 华为帐号（关掉=掉云空间/查找手机）| risk:high
```

`risk:low` runs as is. `medium` runs with a notice. `high` needs `-Force`.

Two hard blocks on top of that. Packages like `systemui`, `settings`, `providers.*`, `webview`, `documentsui` and the stock launchers are refused even if they appear in a profile. The phone's current default keyboard is refused too. That second block is not theoretical; it came up during testing, see below.

A package that isn't on the phone is marked `MISS` and skipped. So a typo or a different ROM version does nothing at all instead of breaking something.

Six profiles ship today: `aosp/safe`, `aosp/aggressive`, `miui/safe`, `miui/aggressive`, `emui/safe`, `server`.

## Tested on real phones

Two devices, both real hardware.

**Redmi Note 10 Pro** (M2104K10AC, Android 13 / MIUI 14 `V14.0.7.0.TKPCNXM`, 7.5GB RAM, 327 packages)

Ran 5 `risk:low` entries: ad solution, analytics, bug report, Mi Music, Mi Video.

| | Before | After |
|---|---|---|
| Disabled packages | 7 | 12 |
| Available memory | 4303 MB | 4330 MB |

Memory went up 27MB, which is noise. Those five apps weren't running anyway. Don't use memory as the selling point; the package count is the hard number. Memory needs half an hour of idle time to mean anything, see `docs/03-measure.md`.

Two problems came out of this round and both are fixed:

1. `miui/safe` had 23 entries, and only 12 of them exist on this phone. The other 10 were legacy package names from older MIUI (MSA, weather, notes, compass, radio and so on are renamed or gone on MIUI 14). The profile was rewritten against the device, and the old names are grouped at the end and marked as legacy.
2. This phone's default input method is `com.baidu.input_mi`, which was on the list. Running the profile as it was would have left the phone with no keyboard. The script now reads the default input method first and refuses:

```
[FAIL] com.baidu.input_mi                    这是当前正在用的输入法，关了就没键盘
```

**Honor 6X** (BLN-AL20, Android 7.0 / EMUI 5, 3.7GB RAM, 133 packages)

Ran the screensaver package through the full cycle: disabled count 10 → 11 → 10. The state file was written and cleaned up as expected. That run is the GIF at the top.

## Tested / not tested

| Item | Status |
|---|---|
| Windows 11 + PowerShell 7.6.4 | Tested end to end |
| Windows + PowerShell 5.1 | Not tested. The script is written for 5.1 syntax and saved as UTF-8 BOM, but I had no 5.1 machine on hand |
| macOS / Linux (pwsh 7) | Not tested. The script only uses built-in pwsh features, so it should work |
| Honor 6X / Android 7.0 / EMUI 5 | Tested, all 25 profile names checked |
| Redmi Note 10 Pro / Android 13 / MIUI 14 | Tested, profile rewritten from device |
| Input-method guard | Tested, default IME refused |
| Samsung / OPPO / vivo / OnePlus | Not done. PRs following `docs/02-profiles.md` are welcome |
| Termux setup | Documented, not tried step by step |

If it hasn't been run, it isn't called "supported" here.

## What no-root can't do

- CPU governor, kernel parameters, `build.prop`: all need root
- Packages in the system partition can't be deleted, only hidden for the current user, and some come back after a system update
- No system-level autostart control; the only lever is disabling packages to cut wake-up paths

`docs/01-why-no-root.md` covers the limits of each method.

## Safety notes

Snapshot first, dry run first, keep a batch under ten packages.

Don't touch push frameworks, payment apps, the gallery or the security center. That's why they're marked `risk:high`. Don't disable the keyboard either; the script blocks the current default one, but if you switch keyboards, check again.

Banking and government apps check for USB debugging. Turn Developer options off when you're done.

If something goes wrong, run `restore -Execute`. If that fails, factory reset.

## Docs

The docs are in Chinese for now.

- `docs/01-why-no-root.md`: what no-root can and can't do
- `docs/02-profiles.md`: profile syntax, risk tiers, adding your own ROM
- `docs/03-measure.md`: how to measure, and four ways to fool yourself
- `docs/04-faq.md`: connection issues, rollback, push notifications, battery swelling
- `termux/setup.md`: sshd, wake lock, remote access

## License

MIT