<div align="center">
  <img src="assets/logo.svg" width="132" alt="K70U SmartGov" />

  <h1>K70U SmartGov</h1>

  <p><b>Smart Governor for Redmi K70 Ultra</b><br />
  Adaptive scene-aware tuning module for the Redmi K70 Ultra (rothko)</p>

  <p>
    <a href="README.md">中文</a>
    ·
    <a href="https://leaves-body.github.io/K70U-SmartGov/">Website</a>
    ·
    <a href="https://github.com/leaves-body/K70U-SmartGov/releases">Releases</a>
    ·
    <a href="https://github.com/leaves-body/K70U-SmartGov/issues">Issues</a>
  </p>
</div>

---

## About

**K70U SmartGov** is a scene-aware tuning module built specifically for the
**Redmi K70 Ultra / Xiaomi 14T Pro** (codename `rothko`, Dimensity 9300+,
HyperOS). Works with Magisk / KernelSU / APatch. Every parameter it touches
can be fully restored.

Flash it and forget it — no setup required. The module detects what you are
doing (daily use / gaming / screen off / night / low battery / overheating /
charging) and switches between **Balanced / Powersave / Performance** profiles
in real time: battery-friendly for daily use, full power for games, automatic
cool-down when hot. Boot failures roll back automatically, so it is safe even
with temporary root.

> Independently developed and tuned on a real K70 Ultra.
> **Other devices are not guaranteed to work. Back up before flashing.**

## Why SmartGov

| Feature | Description |
|---|---|
| **Zero setup** | Default `auto` profile works right after flashing and rebooting |
| **Scene-aware scheduling** | Three profiles auto-switch with per-app policies: gaming / daily / screen-off / night / low battery / overheating / charging |
| **Battery + smoothness** | Light-load power saving, instant ramp-up in the foreground, full power in games |
| **Deep thermal control** | Separate CPU / battery temperature sensing to avoid false throttling; charging thermal guard (46°C) protects the battery |
| **Smart GPU capping** | 45% cap in Powersave, 85% in Balanced, full speed in Performance; MTK GED backend supported |
| **WebUI + Manager app** | The module WebUI is a lightweight status/emergency entry; full telemetry, settings and diagnostics live in the SmartGov Manager app |
| **Safe & reversible** | Full backup/restore of every node, auto-rollback after repeated boot failures, device guard against wrong-device flashing, no partition writes |

## How it works

1. **Scene detection** — a daemon samples the foreground app, CPU/battery
   temperature, battery level, time of day and charging state, then picks a
   profile by priority. Foreground detection uses an LSPosed millisecond
   channel with a `dumpsys` fallback.
2. **Parameter delivery** — precise percentage CPU caps, ramp behaviour,
   uclamp, GPU frequency and background cpuset groups, written only to
   whitelisted kernel nodes with path validation.
3. **Cooperation with stock thermal control** — "tighten only, never loosen":
   when the OEM thermal daemon caps frequencies, SmartGov yields instead of
   fighting it; releasing a limit only removes SmartGov's own restriction.
4. **Fully reversible** — every node is backed up before writing (PPM
   supported in three node formats); `restore` only undoes SmartGov's own
   changes and never touches stock settings.

## Download

- **Module**: [K70U-SmartGov-module.zip](https://github.com/leaves-body/K70U-SmartGov/releases/latest/download/K70U-SmartGov-module.zip) — direct link, always points to the latest release
- **Manager app**: [SmartGov-Manager-app.apk](https://github.com/leaves-body/K70U-SmartGov/releases/latest/download/SmartGov-Manager-app.apk) — direct link, Android 8.0+

## Install

1. Download the latest module ZIP from the links above (or the [Releases page](https://github.com/leaves-body/K70U-SmartGov/releases))
2. Open Magisk / KernelSU / APatch → Modules → Install from storage, pick the ZIP
3. Reboot — **no configuration needed**, the module starts working automatically
4. Open the WebUI from your module manager for status and emergency actions; use the SmartGov Manager app for full settings

> Upgrading: just flash the new ZIP over the old one; existing config is kept
> and migrated. Disabling/uninstalling restores everything with no leftovers.

## Safety

- **Boot guard** — auto-disable + rollback after repeated incomplete boots,
  with a snapshot saved to `log/guard-snapshot.log`
- **Device guard** — refuses to activate on non-`rothko` devices
- **Backup/restore** — `ctl.sh restore` reverts everything in one command
- **Write whitelist** — only supported kernel nodes may be written

## License

MIT — see [LICENSE](LICENSE).
