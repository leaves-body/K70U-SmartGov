<div align="center">
  <img src="assets/logo.svg" width="132" alt="HyperServo" />

  <h1>HyperServo</h1>

  <p><b>HyperServo for Xiaomi / Redmi / POCO</b><br />
  Universal scene-aware tuning module · Rust daemon · Dimensity / Snapdragon</p>

  <p>
    <a href="README.md">中文</a>
    ·
    <a href="https://leaves-body.github.io/HyperServo/">Website</a>
    ·
    <a href="https://github.com/leaves-body/HyperServo/releases">Releases</a>
    ·
    <a href="https://github.com/leaves-body/HyperServo/issues">Issues</a>
  </p>

  <p>
    <a href="https://github.com/leaves-body/HyperServo/releases/latest"><img alt="release" src="https://img.shields.io/github/v/release/leaves-body/HyperServo?label=release&color=2f3640&labelColor=555" /></a>
    <a href="https://github.com/leaves-body/HyperServo/stargazers"><img alt="stars" src="https://img.shields.io/github/stars/leaves-body/HyperServo?label=stars&color=2f3640&labelColor=555" /></a>
    <a href="https://github.com/leaves-body/HyperServo/issues"><img alt="issues" src="https://img.shields.io/github/issues/leaves-body/HyperServo?label=issues&color=2f3640&labelColor=555" /></a>
    <img alt="android" src="https://img.shields.io/badge/Android-14%2B-3ddc84?labelColor=555" />
    <img alt="root" src="https://img.shields.io/badge/Magisk%20KernelSU%20APatch-8b5cf6?labelColor=555" />
    <img alt="version" src="https://img.shields.io/badge/version-v3.0.4-3277f6?labelColor=555" />
  </p>
</div>

---

## About

**HyperServo** is a universal scene-aware tuning module for
**Xiaomi / Redmi / POCO** devices (Dimensity / Snapdragon, HyperOS incl.
HyperOS 4). Module id `hyperservo`, companion app `com.hyperservo.app`,
currently **v3.0.4 (stable)**. A native Rust daemon handles scheduling/tuning/
telemetry; Shell handles fence/Joyose/refresh linkage (the display fence is
off by default and opt-in from the app). 81 config keys. Works with Magisk / KernelSU / APatch. Every parameter it touches
can be fully restored.

Flash it and forget it — no setup required. The module detects what you are
doing (daily use / gaming / screen off / night / low battery / overheating /
charging) and switches between **Balanced / Powersave / Performance** profiles
in real time: battery-friendly for daily use, full power for games, automatic
cool-down when hot. Boot failures roll back automatically, so it is safe even
with temporary root.

> Independently developed, tuned on a real K70 Ultra and generalized.
> **Unsupported features are greyed out; missing nodes yield gracefully.
> Back up before flashing.**


## Why HyperServo

| Feature | Description |
|---|---|
| **Zero setup** | Default `auto` profile works right after flashing and rebooting |
| **Scene-aware scheduling** | Three profiles auto-switch with per-app policies: gaming / daily / screen-off / night / low battery / overheating / charging |
| **Battery + smoothness** | Light-load power saving, instant ramp-up in the foreground, full power in games |
| **Deep thermal control** | Separate CPU / battery temperature sensing to avoid false throttling; charging thermal guard (46°C) protects the battery |
| **Smart GPU capping** | 45% cap in Powersave, 70% in Balanced, full speed in Performance; Dimensity GED / Snapdragon GPU backends |
| **WebUI + Manager app** | The module WebUI is a lightweight status/emergency entry; full telemetry, settings and diagnostics live in the HyperServo Manager app |
| **Safe & reversible** | Full backup/restore of every node, auto-rollback after repeated boot failures, capability probing and conflict-module detection, no partition writes |

## How it works

1. **Scene detection** — a daemon samples the foreground app, CPU/battery
   temperature, battery level, time of day and charging state, then picks a
   profile by priority. Foreground detection uses an LSPosed millisecond
   channel with a `dumpsys` fallback.
2. **Parameter delivery** — precise percentage CPU caps, ramp behaviour,
   uclamp, GPU frequency and background cpuset groups, written only to
   whitelisted kernel nodes with path validation.
3. **Cooperation with stock thermal control** — "tighten only, never loosen":
   when the OEM thermal daemon caps frequencies, HyperServo yields instead of
   fighting it; releasing a limit only removes HyperServo's own restriction.
4. **Fully reversible** — every node is backed up before writing (PPM
   supported in three node formats); `restore` only undoes HyperServo's own
   changes and never touches stock settings.

## Download (v3.0.4 stable)

- **Module**: [HyperServo-module.zip](https://github.com/leaves-body/HyperServo/releases/latest/download/HyperServo-module.zip) — direct link, always points to the latest release
- **Manager app**: [HyperServo-Manager-app.apk](https://github.com/leaves-body/HyperServo/releases/latest/download/HyperServo-Manager-app.apk) — direct link, Android 8.0+
- **China mirror (faster)**: [Module ZIP (gh-proxy)](https://gh-proxy.com/https://github.com/leaves-body/HyperServo/releases/latest/download/HyperServo-module.zip) · [App APK (gh-proxy)](https://gh-proxy.com/https://github.com/leaves-body/HyperServo/releases/latest/download/HyperServo-Manager-app.apk)

## Install

1. Download the latest module ZIP from the links above (or the [Releases page](https://github.com/leaves-body/HyperServo/releases))
2. Open Magisk / KernelSU / APatch → Modules → Install from storage, pick the ZIP
3. Reboot — **no configuration needed**, the module starts working automatically
4. Open the WebUI from your module manager for status and emergency actions; use the HyperServo Manager app for full settings

> v3.0.0 is a brand-new module id and app package and does not overlay the
> old one: export config in the old app, disable the old module
> (k70u_smartgov), flash the new module, install the new app and import.
> Never run old and new modules together. Bypass charging / charge limit
> have been removed; the display fence is off by default and opt-in. Disabling/uninstalling restores everything with no leftovers.

## Safety

- **Boot guard** — auto-disable + rollback after repeated incomplete boots,
  with a snapshot saved to `log/guard-snapshot.log`
- **Universal adaptation** — capability/topology probing for Xiaomi / Redmi /
  POCO (Dimensity / Snapdragon); unsupported features are greyed out and
  missing nodes yield gracefully; conflict-module detection included
- **Backup/restore** — `ctl.sh restore` reverts everything in one command
- **Write whitelist** — only supported kernel nodes may be written

## Changelog

### v3.0.4 (stable, current) — persistent refresh lock · Snapdragon restore closure · 7s Gen 2 support · App v3.0.4

- **Refresh lock holds under system battery saver**: user-enabled refresh locks keep the SurfaceFlinger physical mode lock and protect settings snapshots from being overwritten by 60Hz saver values.
- **Snapdragon restore closure**: adds `boost_freq` restore, default fallbacks for `idle_timer`/`core_ctl` (`core_ctl`), and avoids false failure reports under OEM thermal caps; `dev_therm.active` cleaned on uninstall.
- **SoC support extended**: adds Snapdragon 7s Gen 2 (`SM7435` / `parrot`), 7s Gen 3, 7 Gen 1, 7 Gen 3 and Dimensity 7200-Ultra (`MT6886`) to both install and runtime guards. Two-cluster CPUs with low cluster >= 2.6GHz tuned as performance cluster.
- **App v3.0.4** (versionCode 62): quick thermal-preset switcher in performance mode and liquid glass droplet dock; recommended module version synced to v3.0.4.

### v3.0.3 (previous) — native Rust tuning & telemetry · 2s wake-screen watch slice · GPU OEM-thermal yield · app v3.0.3
- **Rust native core**: daemon, apply engine, power control and JSON telemetry run in static `hyperservod` (`rust_apply` ~0–20ms, `ctl.sh telemetry` execs native binary directly).
- **2-second watch slice**: wakes immediately on foreground game / burst load for 2–4s ramp-up; hysteresis retained on ramp-down.
- **GPU yield**: balanced profile defaults to `GPU_BALANCED_PCT=70` (0 = unlimited), yields to lower OEM thermal limits.
- **Safety loop**: unified `ctl.sh link` for profile & refresh-rate changes; shared `apply.lock` and aligned `boot_id`; watchdog retries up to 3 times and falls back to Shell `scened.sh` (manual override: `HYPERSERVO_FORCE_SHELL=1`).
- **App v3.0.3** (versionCode 61).

### v3.0.2 (stable) — 4-state apply outcomes · bounded reconciliation · link cooldown · app v3.0.2
- **4-state ApplyOutcome**: FullSuccess / PartialSuccess / YieldedToOem / Failed; OEM thermal yield no longer triggers failure retries; bounded reconciliation (1→3→8 ticks).
- **Restore precision**: only restore nodes modified & backed up by HyperServo (avoids stock GKI rc=1).
- **Link cooldown & stale-task drop**: never falsify `last_applied_hz`; regenerate stale pending link tasks for current profile/Hz.
- **QCOM bus boost**: optional DDR/LLCC bus_dcvs boost for performance/game profiles in DEV_MODE.
- **App v3.0.2** (versionCode 60).

### v3.0.1 (stable) — GPU freq compat · wider SoC/device catalog · companion app v3.0.1
- **GPU devfreq hardening**: auto-detect Hz / kHz / MHz units, prefer `/sys/class/devfreq/gpufreq`, verify node writability.
- **SoC catalog expansion**: XRING O1 ASIC variants, XRING O2/O3 and additional Dimensity / Snapdragon models.
- **App v3.0.1**: expanded Xiaomi / REDMI / POCO codename & model catalog (versionCode 59); recommended module version synced to v3.0.1.

### v3.0.0 (stable) — Rust daemon · full rename · universal · companion app v3.0.0
- **Rust daemon**: scheduling/tuning/telemetry moved into a native Rust daemon;
  config saves hot-reload without restart; the watchdog distinguishes crashes
  from intentional stops. Fence/Joyose/refresh linkage stays in Shell.
- **Universal**: Xiaomi / Redmi / POCO, Dimensity / Snapdragon, HyperOS
  (incl. HyperOS 4); unsupported features greyed out, missing nodes yield,
  conflict-module detection included.
- **Power-saving default**: powersave resident for daily use, auto-escalates to
  Balanced under load; Balanced GPU cap 70%.
- **Bypass removed**: bypass charging / charge-limit protection deleted; legacy
  config keys are ignored and pinned to 0.
- **Fence off by default**: the game display fence (refresh-rate/Joyose
  linkage) is off by default and does not force display policy — enable it
  yourself in the app if you want it.
- **Full rename**: module id `hyperservo`, app `com.hyperservo.app`; a brand-new
  module and app that do not overlay the old one. Existing users: disable the
  old module, export config in the old app, import in the new app, and never
  run old and new together. 81 config keys.

### v2.3.4 — daemon race fixes · node-read hardening · renamed HyperServo · Manager v1.3.4
- Fixed daemon restart races and hardened node reads; product renamed to
  **HyperServo** (formerly K70U SmartGov) with id/package unchanged at the
  time (fully renamed in v3.0.0, see above). Manager v1.3.4: touch polish and
  a serialized reload queue.

## License

MIT — see [LICENSE](LICENSE).
