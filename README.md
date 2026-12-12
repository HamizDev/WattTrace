# WattTrace

**English** · [简体中文](README.zh-Hans.md)

WattTrace is a charging and battery telemetry project for iPhone and iPad,
derived from [ResistanceTo/MiniWatts](https://github.com/ResistanceTo/MiniWatts).
It retains the upstream [Apache 2.0 LICENSE](LICENSE) and [NOTICE](NOTICE).
The `MiniWatts` Xcode target and source folder names remain internal so that
upstream changes can still be merged.

> **Development / sideload only.** The sensor backend calls private iOS APIs.
> Xcode Cloud / GitHub Actions can compile and archive the project; an
> App Store or public TestFlight release must not be assumed possible.
> An unsigned IPA still needs appropriate signing before it can run on a device.

## Current work

- Primary branch: [`main`](https://github.com/HamizDev/WattTrace/tree/main)
- Upstream integration: manual, reviewed merges from MiniWatts; see [upstream sync](docs/UPSTREAM_SYNC.md).
- Latest published preview: [v0.0.11](https://github.com/HamizDev/WattTrace/releases/tag/v0.0.11); v0.0.12 is in development (release tags determine IPA versions).
- App bundle: `com.hamizdev.WattTrace`
- Widget bundle: `com.hamizdev.WattTrace.Widget`
- App Group: `group.com.hamizdev.WattTrace`
- Shared Xcode Cloud scheme: `WattTrace`

WattTrace incorporates upstream MiniWatts changes through
[`0b519fd`](https://github.com/ResistanceTo/MiniWatts/commit/0b519fda61dfd7b766d4be05fdaa2114f295d5e4),
including the 80%/100% charge forecast, °C/°F selection, iPad layout, more
reliable power-rail/temperature handling, and charge-hold uncertainty.

WattTrace-specific changes include honest wireless history (unmeasured input
power is not 0 W), preserving short battery-only wireless sessions, and
energy-weighted History charge-path efficiency calculated from *paired* rails.

## Build and install

**GitHub Actions (from Windows or macOS)**

1. Open [Actions → Build](https://github.com/HamizDev/WattTrace/actions/workflows/build.yml).
2. Choose **Run workflow**, branch `main`.
3. Download the unsigned IPA artifact after the run succeeds.
4. Sign the IPA with your own Apple developer credentials to sideload it.

The workflow now publishes `WattTrace-unsigned-ipa`, containing
`WattTrace-unsigned.ipa`. The internal Xcode executable remains
`MiniWatts.app`, but the installed App displays as WattTrace.

**Xcode / Xcode Cloud (macOS setup)**

Open `MiniWatts.xcodeproj`, select the `WattTrace` shared scheme, and set your
Apple Developer Team on the app, WidgetExtension and WattTraceWatch targets
with automatic signing. Verify the iPhone app and widget App Group matches the value above. For first-time cloud
configuration, see [XCODE_CLOUD.md](XCODE_CLOUD.md). Build with Xcode 26+;
iOS/iPadOS 17+ is the deployment target.

A watchOS 11+ companion is embedded in the iPhone app. It monitors the Watch's
battery percentage and charging state using public WatchKit APIs, and transfers
bounded observations via WatchConnectivity. Open Devices → Apple Watch on iPhone.
See [Watch companion setup and limitations](docs/WATCH_COMPANION.md). Real-device
installation and pairing must still be verified; generic sideload tools may not
install or correctly re-sign the embedded Watch app.

## Measurements and limits

The Devices page includes passive audio route information and a manual, bounded standard Bluetooth Battery Service check. AirPods 4 may not expose a readable Battery Service. See [accessory diagnostics](docs/ACCESSORY_DIAGNOSTICS.md). The new WattTrace light/dark iOS icons and watchOS icon use the approved opaque 1024×1024 artwork.

Completed sessions can be exported to Files as CSV or versioned JSON. See [the export schema](docs/EXPORT_SCHEMA.md) for meter alignment, units and legacy data limitations.

**iPhone 17 Pro Max:** a dedicated `iPhone18,2` profile adds separate
physical-SIM/eSIM battery reference presets and a live Device compatibility
screen. See [device notes and validation matrix](docs/DEVICE_COMPATIBILITY.md).


WattTrace reports available USB-C input voltage/current and battery-rail
power, charge sessions, adapter PD profiles, temperature sensors, iOS thermal
state, and an estimated rate derived from battery percentage changes.
The upstream charge forecast is inferred from recent SOC transitions and is
**not** a guaranteed completion time.

The input-side USB-C figure measures the phone-side rail, not the wall
socket. A charger's rated power is a negotiated ceiling, not the current draw.
Input minus cell power includes device consumption and charging-path losses:
**it is not a direct measurement of heat**.

MagSafe may expose a coil voltage but no matching input-current sensor.
In that case input power, input energy and input-derived efficiency are
unavailable rather than 0. Thermal channels with known sentinel behaviour are
excluded from *derived* measurements while remaining visible in Raw Data.

Battery capacity and cycle values from the existing registry are optional,
and often unavailable on sandboxed physical devices. Imported Analytics
reports are historical, not a live sensor substitute. Paired-device battery
levels depend on actual OS-provided records. iOS controls widget/Live Activity refresh,
and the app cannot promise uninterrupted one-second background sampling.

## Project notes and attribution

- [WATTTRACE.md](WATTTRACE.md): fork-specific changes and upstream-sync notes
- [XCODE_CLOUD.md](XCODE_CLOUD.md): CI and signing setup
- [Upstream engineering notes](CLAUDE.md): sensor and Swift implementation notes
- [Upstream MiniWatts](https://github.com/ResistanceTo/MiniWatts): original project

WattTrace is independently maintained and derived from MiniWatts; it is not an official MiniWatts release.
See [NOTICE](NOTICE) for upstream and third-party attribution.

### Battery health (v0.0.12 development)

Devices → Battery health imports user-selected daily Analytics files through Files. It reports available battery cycle count, capacity, reported health, Qmax, raw Ra and event indicators with the original log date. This is a historical log reader, not a real-time sensor or an authenticity test. Includes lifetime telemetry, safety counters, capacity/health/cycle/SOC trends, CSV/JSON export and opt-in refresh of a user-selected Files folder. No automatic protected system-log access or new signing entitlements are introduced. See [battery health import and limits](docs/BATTERY_HEALTH.md).

Optional share-sheet import uses a user-created Apple Shortcut receiving Files
and the WattTrace **Import Battery Analytics** action. The app can also show
optional existing registry battery readings separately from imported daily
reports. Full license text and notices are bundled in the app under Settings →
About → Open-source licenses. BattLab is credited in NOTICE as a feature
reference, not an incorporated dependency. See [battery health guide](docs/BATTERY_HEALTH.md).
