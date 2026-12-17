<p align="center">
  <img src="MiniWatts/Assets.xcassets/AppIcon.appiconset/AppIcon-Light.png" width="112" alt="WattTrace app icon">
</p>

<h1 align="center">WattTrace</h1>

<p align="center">
  Real-time charging telemetry, battery health and historical analysis for iPhone and iPad.
</p>

<p align="center">
  <a href="https://github.com/HamizDev/WattTrace/releases"><strong>Releases</strong></a> ·
  <a href="https://github.com/HamizDev/WattTrace/actions/workflows/build.yml">Builds</a> ·
  <a href="README.zh-Hans.md">简体中文</a> ·
  <a href="LICENSE">Apache-2.0</a>
</p>

WattTrace is an independently maintained, personal open-source utility derived from
[MiniWatts](https://github.com/ResistanceTo/MiniWatts). It combines live power
and thermal measurements with charging-session analysis and, in v0.0.12
development builds, battery health history from Apple Analytics logs.

> **GitHub distribution and sideloading only.** WattTrace uses private iOS
> sensor APIs and is not intended for App Store distribution. The IPA is
> unsigned; sign it with your own credentials before installing.

## Download and install

| Channel | Version | Download |
| --- | --- | --- |
| Published preview | v0.0.13 | [Release and unsigned IPA](https://github.com/HamizDev/WattTrace/releases/tag/v0.0.13) |
| Battery health development | v0.0.12 (unreleased) | [Verified test build](https://github.com/HamizDev/WattTrace/actions/runs/49018704645/artifacts/16635229870) · [PR #14](https://github.com/HamizDev/WattTrace/pull/14) |

1. Download the unsigned IPA from Releases. For the development build, sign
   in to GitHub, download the Actions artifact and extract the ZIP to obtain
   `WattTrace-unsigned.ipa`.
2. Sign and install using your preferred sideloading tool, such as LCSign,
   with your own signing credentials.
3. Launch WattTrace. For the new battery-health module, install the development
   build and open **Devices → Battery health**.

The development artifact is from commit [9d2b101](https://github.com/HamizDev/WattTrace/commit/9d2b101ea1ee4cdda02c8665fe27248fc9189c3d).
Its automated regression tests, IPA build and license packaging checks passed.
An untagged build uses the Xcode project version, so its in-app version may not
say 0.0.12. A successful build does not establish successful device installation,
signing, sensor accuracy or real-device log compatibility. Actions artifacts
expire; see [current builds](https://github.com/HamizDev/WattTrace/actions)
if the linked artifact is no longer available.

## Features

| Area | Capabilities |
| --- | --- |
| Live power | Available USB-C input and battery-rail voltage, current and signed power; live charts, charge state and estimated time to 80%/100%. |
| Thermal | Battery and component temperature, system thermal pressure, heat map, sensor coverage and raw diagnostics. |
| Adapter | Available USB-C PD profiles, negotiated ceiling and charging-path measurements. |
| History | Charge sessions, 5%/10% SOC bands, matched session comparison, thermal-power analysis, CSV/JSON exports. |
| Devices | Optional accessory readings, audio routes, standard Bluetooth Battery Service diagnostics, iPhone 17 Pro Max profile and system monitor. |
| Glances | Widgets, Live Activities, floating meter and Shortcuts live-reading action. |
| Apple Watch | Embedded companion with local battery history, charge-time estimation, experimental hardware power/temperature/health probes, optional system-scheduled background refresh, and WatchConnectivity sync. Sensor access depends on the physical Watch. |
| Battery health (v0.0.12 development) | Analytics log import, capacity/cycle/health trends, lifetime telemetry, Ra fields, safety counters, local history and report export. |

Supports light/dark appearance and adaptive iPhone/iPad layouts. The existing
real-time measurement pipeline remains separate from imported daily reports.

## Battery health — v0.0.12 development

Open **Devices → Battery health**.

- Reported health percentage, cycle count, design capacity, NCC, raw maximum
  capacity, FCC, Qmax, capacity ratios and capacity difference.
- Capacity, reported health, cycle-count and daily charge-range history.
- Weighted Ra and available Ra table entries; reported lifetime voltage/current
  extrema, raw temperature and operating-time fields, ChemID and firmware.
- Manufacturing-week code, serial-change and unexpected-power-off indicators,
  safety-event counters and their coverage. These are not authenticity verdicts.
- Optional live registry readings, kept separate from historical observations.
- Local, dated history with deduplication and nonconflicting same-day enrichment;
  selected raw-field copying and CSV/JSON export.

### Import options

| Method | How it works |
| --- | --- |
| Files | In iOS Settings → Privacy & Security → Analytics & Improvements → Analytics Data, save a daily Analytics log to Files. In WattTrace, tap Import Analytics logs. |
| Share sheet | Once in Shortcuts, create a shortcut that accepts Files from the share sheet, add WattTrace's Import Battery Analytics action and pass Shortcut Input. Then share a log to that shortcut. |
| Authorized folder | Choose a Files folder containing saved Analytics logs. Opening the battery-health page refreshes up to the newest 45 matching files; a manual refresh is also available. |

Enable Share iPhone Analytics if necessary and wait for a daily report to
be generated. Import logs from one device only; the app cannot authenticate
their origin. Disconnect the folder and clear history before changing devices.

The module does **not** automatically collect protected system logs or include
hotd0g. Share-sheet setup is optional; manual import remains available.
Only selected numeric fields and their dates are archived. Original logs are
not persisted by WattTrace or uploaded. The optional folder bookmark is stored
separately and can be disconnected.

[Battery health guide and measurement definitions](docs/BATTERY_HEALTH.md)

## Compatibility and measurement limits

- Deployment targets: iOS/iPadOS 17.0+, watchOS 11.0+.
- iPhone 17 Pro Max (iPhone18,2): separate SIM-tray/eSIM energy presets and
  real-device historical thermal-sample regression tests. This is not complete
  sensor calibration. [Device validation notes](docs/DEVICE_COMPATIBILITY.md).
- USB-C input watts refer to the phone-side rail, not the wall socket.
  Negotiated PD power is a ceiling, not measured consumption.
- Input power minus cell power includes device load and path losses, not heat alone.
- MagSafe may lack an input-current reading. Unknown input watts, energy and
  efficiency are not replaced with zero.
- Battery health logs are historical, not continuous live measurements. Raw
  temperature, operating-time and Ra units require model-specific validation.
  Missing fields stay unknown; independent voltage/current maxima are not
  combined into a supposed measured peak wattage.
- AirPods 4 and other accessory battery levels depend on actual OS-provided
  records. Audio visibility does not prove battery access.
- Widget, Live Activity and Watch delivery are controlled by iOS/watchOS;
  uninterrupted background sampling and Watch sideload installation are not
  guaranteed.

## Build from source

Use macOS with Xcode 26 or newer and Swift 6.2 or newer.

~~~bash
git clone https://github.com/HamizDev/WattTrace.git
cd WattTrace
bash scripts/test-soc-analysis.sh
bash scripts/test-thermal-replay.sh
./scripts/build-ipa.sh
~~~

The default build creates an unsigned IPA at
`build/export/WattTrace-unsigned.ipa`. To build in the cloud, open
[Actions → Build](https://github.com/HamizDev/WattTrace/actions/workflows/build.yml),
choose the branch and run the workflow. PR checks and release tags also trigger
CI. For Xcode signing, open `MiniWatts.xcodeproj`, use the shared WattTrace
scheme and configure the app, widget and Watch targets with your own team.

| Target | Identifier |
| --- | --- |
| iPhone/iPad | `com.hamizdev.WattTrace` |
| Widget | `com.hamizdev.WattTrace.Widget` |
| Watch | `com.hamizdev.WattTrace.watchkitapp` |
| App Group | `group.com.hamizdev.WattTrace` |

Internal Xcode target and source directory names remain MiniWatts to simplify
reviewed upstream integration. The primary branch is main; upstream changes are
merged manually. [Xcode Cloud](XCODE_CLOUD.md) · [Upstream sync](docs/UPSTREAM_SYNC.md).

## Documentation

| Guide | Contents |
| --- | --- |
| [Battery health](docs/BATTERY_HEALTH.md) | Import, field definitions, privacy and validation |
| [Device compatibility](docs/DEVICE_COMPATIBILITY.md) | iPhone 17 Pro Max and sensor validation |
| [Export schema](docs/EXPORT_SCHEMA.md) | Charging data, units and historical limitations |
| [Accessory diagnostics](docs/ACCESSORY_DIAGNOSTICS.md) | Bluetooth and AirPods visibility |
| [Apple Watch companion](docs/WATCH_COMPANION.md) | Setup, signing and delivery limits |
| [Development notes](WATTTRACE.md) | WattTrace-specific changes |
| [Engineering notes](CLAUDE.md) | Upstream sensor implementation notes |

## License and acknowledgements

WattTrace is licensed under the [Apache License 2.0](LICENSE). Original
copyright and third-party notices are preserved in [NOTICE](NOTICE).

- [MiniWatts](https://github.com/ResistanceTo/MiniWatts) — original project, Apache-2.0.
- [ChargeSpeed](https://github.com/gregsramblings/ios-charging-monitor) — incorporated upstream sensor work, MIT.
- [Batsie](https://github.com/leptos-null/Batsie) — interface reference only.
- [BattLab](https://github.com/huami1314/BattLab) — battery-health feature reference, GPL-3.0; no source incorporated.

The v0.0.12 development build bundles the full LICENSE and NOTICE and exposes
them under **Settings → About → Open-source licenses**. WattTrace is not an
official MiniWatts or BattLab release.

### v0.0.14

- Full Watch sensor diagnostics, optional zero-value filtering, explicit phone transfer and TXT report export; additional read-only IOPS diagnostics.
- Optional daily refresh of a user-authorized Files log folder, with a preferred hour and foreground catch-up. Does not collect protected system logs.
- hotd0g (GPL-3.0) is credited as a research reference; its implementation is not included. Series 10 electrical mappings are still pending hardware evidence.
