# old-phone-server

> Revive an old Android phone as a 24/7 home server — **without root**.
> One command to debloat, one command to roll back, every change backed by numbers.

**v0.1 (dev)** · Core loop verified on a real device (Honor 6X / Android 7.0): disable `10 → 11`, rollback `11 → 10`.

Most "turn your old phone into a server" guides tell you to `pm uninstall` a pile of packages and **never tell you how to put them back**. This repo treats rollback as a first-class feature: every change is logged to `state/applied.tsv`, and one `restore` undoes all of it.

## Why

1. Old phones are slow because of background bloatware, not because the CPU got old.
2. Debloat guides delete without a rollback path — one wrong package and you reflash.
3. Keeping one awake 24/7 breaks on doze, auto-updates and background kills.

Three commands map to those three problems: `apply`, `restore`, `server`.

## Quick start

```powershell
# Prereq: enable USB debugging, install Android platform-tools
pwsh ./scripts/opkit.ps1 check                              # detect device, show specs
pwsh ./scripts/opkit.ps1 snapshot -Tag before                # baseline
pwsh ./scripts/opkit.ps1 apply -Profile aosp/safe            # dry-run by default
pwsh ./scripts/opkit.ps1 apply -Profile aosp/safe -Execute   # for real
pwsh ./scripts/opkit.ps1 snapshot -Tag after                 # measure
pwsh ./scripts/opkit.ps1 restore -Execute                    # undo everything
```

`apply` without `-Execute` is always a dry run. That is deliberate.

## Commands

| Command | What it does | Writes to device |
|---|---|---|
| `check` | Environment + device self-test | No |
| `snapshot [-Tag name]` | Memory / storage / battery / package counts → `reports/` | No |
| `list [-User\|-System]` | List packages | No |
| `discover <keyword>` | Find package names on *your* ROM | No |
| `apply -Profile <x> [-Execute]` | Debloat by profile | Yes |
| `restore [-Execute]` | Roll back from `state/applied.tsv` | Yes |
| `server -On\|-Off [-Execute]` | 24/7 server settings | Yes |
| `perf -On\|-Off [-Execute]` | Toggle system animations | Yes |

Flags: `-Serial`, `-Adb`, `-Only <pkg>`, `-Force` (allow `risk:high`), `-AllowUninstall`.

## Profiles

Plain text, one package per line, with an explicit consequence note and a risk tier:

```
com.miui.msa.global    # MSA ad service | risk:low
com.xiaomi.market      # Mi App Store (kills auto-update) | risk:medium
com.huawei.hwid        # Huawei account (breaks cloud + find-my-phone) | risk:high
```

`high` requires `-Force`. A hardcoded denylist (`systemui`, `settings`, `providers.*`, `webview`, launchers) is refused unconditionally. Packages that don't exist on your device are reported as `MISS` and skipped — so a wrong ROM name is harmless, not fatal.

Shipped: `aosp/safe`, `aosp/aggressive`, `miui/safe`, `miui/aggressive`, `emui/safe`, `server`.

## Verified on real hardware

Honor 6X (BLN-AL20) · Android 7.0 / SDK 24 · EMUI 5 · 3.7GB RAM · 25GB storage

| Metric | Baseline |
|---|---|
| MemAvailable | 2810 MB / 3730 MB |
| Storage | 2.5G / 25G (11%) |
| Battery | 100% / 28°C |
| Packages | 133 total, 10 disabled |

Full write→rollback round trip (screensaver `com.android.dreams.phototable`): `10 → 11` disabled, then `11 → 10` after `restore`, with the state file auto-cleaned.

## Verified / not verified

| Item | Status |
|---|---|
| Windows 11 + PowerShell 7.6.4 | ✅ tested end-to-end |
| Windows + PowerShell 5.1 | ⚠️ untested (written for 5.1 syntax, saved as UTF-8 BOM) |
| macOS / Linux (pwsh 7) | ⚠️ untested |
| Honor 6X / Android 7.0 / EMUI 5 | ✅ tested, package names checked one by one |
| MIUI 14 / Android 13 | ⚠️ profiles written from known package names, not device-verified |
| Termux setup | ⚠️ documented, not tested step by step |

No feature is labelled "supported" until it has been run. This table is updated as issues come in.

## Docs

- [`docs/01-why-no-root.md`](docs/01-why-no-root.md) — what's possible without root, and what isn't
- [`docs/02-profiles.md`](docs/02-profiles.md) — profile syntax, risk tiers, adding your own ROM
- [`docs/03-measure.md`](docs/03-measure.md) — how to measure (and four ways to fool yourself)
- [`docs/04-faq.md`](docs/04-faq.md) — connection issues, rollback, push breakage, battery swelling
- [`termux/setup.md`](termux/setup.md) — sshd, wake lock, remote access

## Safety

Snapshot first. Dry-run first. Change 5–8 packages at a time. Never disable push frameworks, gallery, security center or payment apps — that's why they're `risk:high`. Banking apps refuse to run while USB debugging is on; turn it off when you're done.

Stuck? `restore -Execute`. Still stuck? factory reset.

## License

MIT