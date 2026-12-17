# WattTrace Watch companion

## Targets and signing

- iPhone app: `com.hamizdev.WattTrace`
- Widget: `com.hamizdev.WattTrace.Widget`
- Watch app: `com.hamizdev.WattTrace.watchkitapp`
- watchOS minimum: 11.0, including Apple Watch Series 10.
- Shared scheme: `WattTraceWatch` for direct Watch builds.
- `WKCompanionAppBundleIdentifier` matches the iPhone bundle identifier.
- The main iPhone target embeds the Watch app under `Watch/WattTraceWatch.app`.

With Xcode and the developer account, use automatic signing and the same team
for all three targets. Keep the iPhone bundle prefix and Watch companion key
consistent if changing IDs. Use an iPhone and paired Watch registered with the
developer team, Developer Mode as required by the installed OS, and the
appropriate paired run destinations. Install/run the phone app, then the Watch
scheme on the paired Watch. Verify both apps open. The unsigned CI IPA is not a
signed installable Watch app; not every sideload tool supports the nested watchOS
bundle. Do not infer Watch installation success from iPhone installation.

## Measurement and sync

- WatchKit supplies percentage and charging state. Invalid levels remain unknown.
- A dedicated sensor actor attempts read-only IOKit battery registry queries
  (`IOPMPowerSource`, then `AppleSmartBattery` when the first has no known fields)
  and the existing IOHIDEventSystemClient vendor power/temperature pages.
  These interfaces are private, can be absent or filtered by watchOS, and have
  not been verified on physical Series 10 hardware.
- Registry voltage (mV), signed instantaneous battery current (mA), temperature
  (hundredths of a Celsius degree), cycle count and explicit capacity fields are
  accepted only within plausible ranges. HID rails require explicit descriptive
  labels and matching source; phone-specific SMC keys are not assumed to map
  to the Watch. Battery net power is signed V × A; charger input is separate.
  Temperature uses the battery zone and maximum identified live chip sensor;
  calibration readings are excluded. Thermal pressure is the public ProcessInfo
  state, not a temperature measurement. Raw numeric readings remain visible in
  the Watch diagnostics page. Unavailable or ambiguous fields display a dash.
- Battery health distinguishes a reported percentage from the observed maximum
  / design capacity ratio. The latter is an estimate, not Apple's health metric.
- Charge prediction uses consecutive increasing level observations within 30
  minutes, at least two level changes and 60 seconds of measured rise. Gaps over
  120 seconds, disconnection, declining level or long plateaus prevent stale
  estimates; the extrapolation does not guarantee an actual full-charge time.

The active scene samples about every 15 seconds. State/percentage changes,
manual sync, and a 60-second heartbeat are recorded and sent. The Watch stores
up to 500 observations locally (atomic writes), including offline and background
samples. Users can enable **Background sampling**, which requests a refresh
about every 15 minutes via WatchKit and SwiftUI background tasks. watchOS grants
the actual runtime based on battery, usage and its scheduling budget; refreshes
can be delayed or omitted. No workout, runtime extension, entitlement change,
or continuous background timer is used. The toggle defaults off.

WatchConnectivity context keeps the latest state; immediate reachable messages
and at most eight outstanding user-info transfers support delivery. A queued
timestamp means handoff, not acknowledgement. The phone validates optional
hardware summaries and supports older percentage/state-only payloads. Devices →
Apple Watch shows the capture time, power, forecast and a hardware detail view;
history is bounded to 500 received observations for the active paired watch.
Missing intervals are not interpolated. Samples older than five minutes or
unusually future-dated are stale. Per-watch storage uses
`WCSession.watchDirectoryURL`; if unavailable, history is memory-only.
Watch observations remain separate from phone sessions, exports and health
records. Raw registry dumps and device identifiers are not transferred.

## Real-device validation

1. Install on iPhone and paired Series 10 (46 mm) with Xcode/developer signing.
2. Launch Watch app, confirm battery percent/state against watchOS.
3. Place on and remove from charger; check charging/full/unplugged transitions.
4. Open iPhone Devices → Apple Watch and compare timestamps.
5. Leave the Watch app or disconnect; verify the card marks old readings stale.
6. Reconnect, reopen Watch app and tap Sync now. Check newest value and history
   ordering; duplicate deliveries must not create duplicate rows. Restart
   the phone app to verify per-watch persistence.
7. Switch active paired watch, if available; confirm previous watch history
   does not appear under the new active watch.
8. Open Watch Sensor diagnostics; record which registry fields and HID services
   are actually readable on the physical S10. Compare reported Watch battery
   health in Settings, and validate power/current direction against charging and
   unplugged behavior. Charger input is not battery net power.
9. Charge across several percentage changes; verify the prediction appears only
   with sufficient samples and disappears after unplugging or a prolonged gap.
10. Enable background sampling, leave the app, and check the timestamp and
    history for actual background observations. Absence of delivery is not a
    hardware reading. Verify disabling the toggle stops future sampling.
11. Confirm ordinary iPhone sessions and exports are unchanged.

References: [WatchKit battery level](https://developer.apple.com/documentation/watchkit/wkinterfacedevice/batterylevel),
[WCSession](https://developer.apple.com/documentation/watchconnectivity/wcsession),
[Adding a watchOS target](https://developer.apple.com/documentation/watchOS-Apps/setting-up-a-watchos-project).

## v0.0.14 diagnostics

Sensor diagnostics lists all available vendor sensor readings (including zero values; optional hide-zero filter), numeric allowlisted registry fields from both battery classes, and IOPS fields only for an explicitly identified internal battery. An explicit Send diagnostics to iPhone action queues a bounded report (up to 512 rows/128 KiB) separately from the observation history. The phone keeps the newest three reports for the active watch and offers copy, preview and UTF-8 TXT export. Compare one charging and one unplugged report. Source tags are retained; an IOPS rail is accepted only when explicit voltage/instantaneous current fields are plausible; no percentage capacity is interpreted as mAh. No Series 10 rail mapping has yet been verified.
