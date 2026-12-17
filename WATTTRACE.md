# WattTrace

WattTrace is an iPhone charging telemetry and analysis app derived from
[MiniWatts](https://github.com/ResistanceTo/MiniWatts).

The upstream Apache License 2.0 `LICENSE` and `NOTICE` files are retained.

## v0.0.1

Initial WattTrace bootstrap:

- user-visible app and widget name: WattTrace;
- app bundle identifier: `com.hamizdev.WattTrace`;
- widget bundle identifier: `com.hamizdev.WattTrace.Widget`;
- app group: `group.com.hamizdev.WattTrace`;
- shared `WattTrace` Xcode scheme for CI/Xcode Cloud;
- wireless charge history preserves unavailable adapter-side power as unknown instead of fake 0 W;
- short wireless sessions are retained when battery-side energy was measured;
- adapter-input minus battery power is described as system load + conversion/path losses, not pure heat;
- History efficiency is energy-weighted from simultaneously sampled input/cell energy;
- observed iPhone18,2 `PMU tdev7` / `PMU tdev8` readings around -25 °C remain in Raw Data; upstream's newer general temperature rejection excludes `tdev` below -10 °C from derived analysis.

The Xcode target and source directory names intentionally remain `MiniWatts` in v0.0.1.
Keeping those internal names makes future upstream merges substantially easier.

## Upstream synchronization: 2026-11-24

Merged upstream MiniWatts through commit `0b519fda61dfd7b766d4be05fdaa2114f295d5e4`:

- More honest missing-power handling and per-channel/pair energy coverage
- Charge-time forecast to 80% / 100% based on recent SOC transitions
- Celsius/Fahrenheit display preferences with Celsius raw telemetry
- iPad adaptive panels and device-specific thermal map
- Input shortfall detection, charge-hold confidence, expanded sensor filtering
- Improved live-history chart continuity and Live Activity update behavior

WattTrace retains its own app/extension identifiers, signing entitlements, shared
Xcode scheme and user-visible branding. The fork also retains battery-only wireless
sessions and computes the aggregate History cell share from paired input/cell energy.

## System Monitor (development)

A new **Devices → System Monitor** detail page collects foreground performance
readings without adding a sixth top-level tab.

- **App CPU**: `getrusage(RUSAGE_SELF)` user + system CPU-time deltas divided
  by elapsed monotonic uptime. The readout is *WattTrace's own process*, not
  device-wide CPU. 100% is one logical core; multithreaded use can exceed 100%.
- **Display callbacks**: `CADisplayLink` callback count per measured second
  while this page is visible, beside the display's advertised maximum refresh.
  This is not a direct hardware panel frequency or another app's rendering FPS.
- **Thermal**: `ProcessInfo.thermalState` and Low Power Mode. These public
  statuses are not numeric CPU temperatures.
- Sampling stops when this detail page disappears or the app leaves the active
  scene. No new private API dependency is introduced by System Monitor.

**Validation status:** sources and localization are committed; Xcode/iPhone
runtime testing is pending. The previous GitHub Actions run was cancelled before
executing steps, so it did not deliver a compiler diagnostic.

## iPhone 17 Pro Max device profile (development)

- Detects `iPhone18,2` and displays the model name without assuming its SIM hardware.
- Offers physical SIM (4,823 mAh / approximately 18.7 Wh) and eSIM-only
  (5,088 mAh / approximately 19.7 Wh) battery reference presets, retaining custom
  settings and the upstream provisional default.
- Adds Devices → Device compatibility with live rail availability, accepted/
  rejected temperature counts and model-specific caveats.
- Reuses the existing sensor snapshot; no duplicate HID client or fabricated
  wireless input reading.
- Preserves upstream temperature sentinel filtering and the distinction between
  measured power and a negotiated ceiling.

See [Device compatibility and real-device test matrix](docs/DEVICE_COMPATIBILITY.md).
Fresh compile and device validation are pending.

## SOC-banded session analysis (development)

Open History → a completed charge → SOC band analysis. Toggle 5% / 10%
bands; 100% is separate from the final taper band. New sessions aggregate
the existing one-second snapshots into at most 21 buckets, independent of
the thinned curve. Means use trapezoid weighting and each metric's own valid
interval duration; peaks are actual sampled maxima. Battery watts remain
signed. Only adjacent samples in the same five-percent bucket with a
positive interval of at most 10 seconds are integrated. Missing SOC,
app pauses, and band transitions break continuity. Thermal durations require
matching states at both endpoints; older files only distinguish high/not-high.

The optional persisted aggregate is backward-compatible. Earlier history
is rebuilt from stored curve points and labelled separately because it may
contain carried-forward SOC, thinned samples or ambiguous legacy zeros.
No estimated charger input is invented for wireless sessions.

The comparison-ready aggregation model and its regression tests are
Foundation-only. Run `bash scripts/test-soc-analysis.sh` with Swift 6.2+.
The build workflow runs the same tests before packaging the IPA.

## Matched charging-session comparison (stage 2)

From History or a completed session's detail, open **Compare sessions** and
choose two different completed records. A and B are explicit selections; use
the tag button on a session detail to save an optional test label (e.g.
charger, cable, case and ambient conditions). Existing history decodes absent
labels as nil. The reported adapter name remains separate from the manual label.

Select 5% / 10% groups and input watts, signed battery-rail watts, mean battery
temperature, mean hotspot temperature or high thermal pressure. Each metric
requires at least ten valid seconds per side in the same 5% base band. The
10% view uses only common 5% constituents, with the smaller of the two measured
durations as the identical weight in each session. A/B values, signed B−A
difference, matched sub-bands and per-side measurement coverage are shown.
100% stays separate. Missing values never become zero; inadequate or
non-overlapping data is not ranked. Temperature differences convert °C to °F
by scale alone, and high-pressure differences are percentage points.

History reconstructed from older curve samples is visibly marked as less
certain. This is a comparison within SOC bands, not exact matching of
temperature, SOC within the band or other experimental conditions. A common
adapter name is not proof of the same charger, and path resistance cannot be
attributed solely to the cable.

The comparison model is Foundation-only. The existing SOC regression test
script now covers shared weighting, non-overlapping sub-bands, short coverage,
unavailable input, measured zeros, signed battery watts, thermal metrics and
separate full-charge bands. CI must pass both the tests and the Xcode build
before this revision is considered compile-verified.

## Thermal and power analysis (stage 3)

Open History → a completed session → **Thermal and power analysis**.
Select measured input or signed battery-rail watts, and battery temperature or
the hottest accepted sensor. The SOC panel describes the first-to-last change
between adequately measured 5% bands (10 valid seconds per band), excluding
100% hold. It is not a diagnosis of a charge limiter.

New sessions save bounded thermal-power sufficient statistics for at most
100 integer SOC levels (0–99%). Only consecutive readings with identical
valid integer SOC, valid channel endpoints and a positive interval of at most
10 seconds contribute; pausing breaks continuity. For temperature regression
each interval contributes its paired midpoint and measured duration. Center
temperature and power separately within each integer SOC level using stable
online moments, then pool the centered sums of squares/cross-products to
compute descriptive Pearson r and W/°C. At least 20 seconds and 3 intervals per
eligible level, 60 seconds and 6 intervals overall, and pooled within-level
standard deviations of at least 0.1 °C and 0.1 W are required. Slope conversion
to Fahrenheit multiplies by 5/9. Report actual support and paired coverage.
No p-values, independent-observation assumption, or causal attribution.

For system thermal pressure, use only intervals with matching known endpoint
states, grouped as nominal/fair versus serious/critical (legacy history
retains its high/non-high flag). Match the two groups by integer SOC with
at least 20 measured seconds per group; apply the smaller duration as the
same weight to both groups. Report signed high-minus-lower difference and
matched support, not an inferred charging-controller limit. Missing channels
stay unknown and negative battery watts remain signed.

The optional aggregate is backward compatible. Earlier sessions reconstruct
thermal statistics from saved curve points, clearly marked as such even if
their separate SOC aggregates were recorded live. This cannot recover lost
samples or missing legacy metadata. The existing Foundation-only CI
regression script now also checks confounding across SOC levels, within-level
correlation, matched thermal pressure, missing channels, valid zero watts,
flat data, pauses, transitions, gaps, serialization and full-charge exclusion.

## CSV / JSON export (stage 4)

Open **History → Export charging data** for all completed records, or the
same link in an individual session detail. A local Files save dialog offers:
session summary CSV, saved curve samples CSV, SOC bands CSV (both widths),
thermal relationships CSV, and complete schema-versioned JSON.

The serializer runs off the main actor. Timestamps are ISO 8601 UTC with
milliseconds; numerical CSV cells are locale-independent and UTF-8 BOM
supports Excel. Missing optional values are empty cells / absent JSON keys;
negative and zero numerical values remain numerical. Text fields are quoted
and potentially executable spreadsheet formulas are escaped in CSV only.
JSON preserves original text. No upload or automatic sharing is performed.

New sessions record the capture model, OS and app version/build (not a
unique device identifier), and additional metadata at saved curve points:
actually observed SOC, USB/wireless/battery rail V/A, partial input watts,
negotiated voltage/current ceiling, thermal pressure, charge/hold state.
This is not an additional sensor scan or a full-resolution raw HID export.
Older records keep absent fields absent; their ambiguous legacy stored
zeros and potentially thinned/carried-forward samples are labelled.

The JSON contains both SOC widths and thermal sufficient statistics plus
computed relationship and pressure results. The SOC CSV includes a width
column; filter one width before summation. The thermal CSV repeats pressure
results per temperature channel. See [Export schema](docs/EXPORT_SCHEMA.md).
Foundation-only regression checks cover schema, CSV quoting/formula
protection, column counts, signed watts, unknown versus measured zero,
legacy fields, UTC timestamps and JSON structure.

## Apple Watch companion (stage 5 and telemetry extension)

The embedded SwiftUI `WattTraceWatch` target (watchOS 11+) uses WatchKit for
level and state, and a separate sensor actor for read-only experimental battery
registry and HID telemetry. It shows measured voltage/current, paired signed
power, battery and identified chip temperatures, available gauge capacities
and cycles, public thermal pressure, diagnostics and a recent-level charge
forecast. No unavailable fields are assumed zero and no phone-specific sensor
key is treated as a confirmed Watch mapping. Real Series 10 validation is pending.

The active app samples about every 15 seconds and keeps up to 500 observations
locally, with a minute heartbeat and immediate state changes/manual requests.
An opt-in background refresh requests a preferred 15-minute interval; watchOS
controls actual delivery. The phone separately retains up to 500 received
observations for the active Watch, with sample timestamps, stale labels and
optional hardware detail. These observations are omitted from iPhone session
analysis and exports. CI checks compilation and embedding, not signing,
physical sensor access, installation or background delivery.
See [Watch companion](docs/WATCH_COMPANION.md).


## Accessory visibility diagnostics (post-v0.0.1)

Devices now contains a passive Current audio output panel. It reads only the
app's `AVAudioSession.currentRoute.outputs` names/types on appearance, audio
route change, foreground return or manual refresh. It does not activate or
reconfigure audio, connect to peripherals, scan BLE, infer hardware identities
from names, or claim to read AirPods battery data.

The BatteryCenter empty-state wording now distinguishes an empty returned
device list from an inaccessible service. Prior sandboxed-device observations
showed powerd XPC access failures, but an empty list does not prove that a
specific current call was denied. AirPods left/right/case levels and battery
health remain unavailable unless actual battery records are returned. The
system Batteries widget has its own access; ordinary developer signing is
not evidence of equivalent permissions. Real-device AirPods 4 testing pending.

## v0.0.2 — identity and accessory diagnostics

- Replace the previous iOS/watchOS Icon Composer assets with the approved
  opaque 1024×1024 light/dark PNG artwork. iOS uses a default and dark
  luminosity variant; watchOS uses the dark artwork with system masking.
  The Widget is not a separately installed app.
- Add an opt-in, bounded public CoreBluetooth Battery Service diagnostic.
  Discover system-connected 180F peripherals or scan for that service for
  ten seconds; only connect after explicit candidate selection, read 2A19,
  keep service instances separate and cancel on timeout, exit or background.
  No persistent accessory identifiers, automatic pairing or proprietary
  AirPods data decoding. Unknown is not zero.
- Avoid republishing unchanged BatteryCenter device lists and refresh
  diagnostics on bridge status changes. Add decoder and asset regression
  checks. The app version is 0.0.2 on all three targets; untagged builds no
  longer inherit the nearest old release tag.
- AirPods 4 standard battery availability and actual device icon rendering
  still require real-device validation. See docs/ACCESSORY_DIAGNOSTICS.md.

## v0.0.3 — thermal evidence and accessory visibility

- Replace inherited iPhone Air-only wording in Thermal and Settings with
  actual model/current sensor coverage. Distinguish earlier iPhone18,2
  observations from present-device calibration. Share a reduced thermal
  report using existing snapshots; calibration is visibly marked.
- Replay de-identified temperature readings from the 2026-09-26 iPhone18,2
  raw dump through production PowerSnapshot on CI. Expected: 30 raw
  temperature values, 2 rejected tdev sentinels, 1 non-live calibration
  channel, 37.9 °C cell, 43.7 °C charger, 43.8 °C hottest.
  This checks interpretation, not new hardware calibration.
- Show BatteryCenter external record count and last check with manual
  refresh. Do not draw a zero/low gauge for missing accessory percentages.
- Add separate 10-second case-open BLE visibility diagnostic (512 reports
  maximum). Count public advertisement metadata only; no connection,
  payload storage, device identifiers, ownership assignment or battery
  decoding. Standard BAS reads remain separate. AirPods 4 battery access
  remains unverified/unavailable if the OS does not expose real records.

## v0.0.4 — report sharing fallback

- Capture the thermal report only when Copy or View is pressed, rather than
  rebuilding a changing ShareLink payload on every sensor sample.
- Add direct clipboard copying, selectable frozen report preview, UTF-8
  plain-text export through Files, and optional system sharing from the
  captured report. The clipboard path does not require a share extension.
- Retain a completed case visibility report in memory if the app backgrounds;
  the BLE probe still stops and releases its state. Clear the stored report
  when leaving the diagnostic or starting another check.
- Add regression tests for immutable report content, UTF-8 and filenames.
  UI presentation and LCSign-resigned device behavior still require testing.

## Primary branch and upstream integration

As of 2026-11-24, WattTrace uses `main` as its primary branch. The historical
version branches and tags remain references to earlier work. Upstream changes
are reviewed and merged on dedicated integration branches, rather than replacing
WattTrace with upstream or relying on the GitHub fork relationship.
See [manual upstream synchronization](docs/UPSTREAM_SYNC.md). The pre-detachment
PR descriptions and release notes are archived in [docs/archive](docs/archive/).

### Battery health (v0.0.12 development)

Devices → Battery health imports user-selected daily Analytics files through Files. It reports available battery cycle count, capacity, reported health, Qmax, raw Ra and event indicators with the original log date. This is a historical log reader, not a real-time sensor or an authenticity test. Includes lifetime telemetry, safety counters, capacity/health/cycle/SOC trends, CSV/JSON export and opt-in refresh of a user-selected Files folder. No automatic protected system-log access or new signing entitlements are introduced. See [battery health import and limits](docs/BATTERY_HEALTH.md).

Optional share-sheet import uses a user-created Apple Shortcut receiving Files
and the WattTrace **Import Battery Analytics** action. The app can also show
optional existing registry battery readings separately from imported daily
reports. Full license text and notices are bundled in the app under Settings →
About → Open-source licenses. BattLab is credited in NOTICE as a feature
reference, not an incorporated dependency. See [battery health guide](docs/BATTERY_HEALTH.md).

### v0.0.14 diagnostic and authorized-folder scheduling

Explicit Watch sensor reports are separate from history, with the raw HID rows, IOPS/registry allowlists, state and time. The phone retains three reports per active paired Watch and reuses the standard diagnostic report export. The Apple Watch hardware rail mapping remains provisional. Daily Analytics refresh is opt-in and limited to the user's previously selected Files folder; protected system logs and exploit mechanisms are not included. iOS may defer background tasks.
