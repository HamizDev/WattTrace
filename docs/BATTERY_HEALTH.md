# Battery health / 电池健康（v0.0.12 development）

## Scope and import

Devices → Battery health reads daily Apple Analytics logs supplied by the user.
The existing live sensors, Apple Watch, widgets, entitlements and charging
history are unchanged. Implementation is original to WattTrace under Apache-2.0.
BattLab inspired the feature scope; no BattLab or hotd0g implementation is included.
No sandbox escape or protected system-directory access is attempted. hotd0g (lostfnm, GPL-3.0; upstream claims iOS 15.0–27.3 RC compatibility) is acknowledged as a research reference only.

1. Settings → Privacy & Security → Analytics & Improvements → Analytics Data.
2. Share Analytics logs to Files (enable Share iPhone Analytics if necessary).
3. Import up to 20 selected files, or choose a dedicated Files folder and let
   the page refresh its newest 45 matching Analytics files when opened or on demand.
4. Import logs from **one device only**. The app cannot authenticate their
   origin. Disconnect the folder and clear the archive before switching devices.

Folder access uses the system document picker, an explicitly selected directory,
a saved minimal security-scoped bookmark, and coordinated read-only access.
No recursive scan, symlinks, system path probes or file modification. Optional daily background refresh is restricted to this same user-selected folder. At most 4096 immediate entries are considered, and the newest 45
matching Analytics names are imported. Expired or revoked access falls back to
manual import. This does not automatically collect protected iOS system logs.
Bookmark and provider behavior still require real-device testing.

Files are limited to 32 MiB each, archive to 730 distinct days. The parser accepts
JSON objects, arrays and newline-delimited JSON. The dated metadata header is
preferred; a valid Analytics-YYYY-MM-DD filename is the fallback. Undated files
are rejected. Conflicting fields within a file are omitted. Same-day records can
be enriched with additional nonconflicting fields (including reimports after a
parser upgrade); conflicting observations preserve existing data.

## Share-sheet import (optional Shortcuts setup)

Create an Apple Shortcut that receives Files from the share sheet, add
WattTrace's Import Battery Analytics action, set its Analytics log parameter
to Shortcut Input, and optionally add Show Result. From a daily Analytics log,
share to this shortcut. This requires one-time user setup; WattTrace does not
install a share extension or register a broad file type handler. The action
receives one explicitly shared file, uses the same parser and archive as the
manual importer, and returns a status string (added, enriched, duplicate,
conflict, full or an error). For a file URL, use coordinated security-scoped
reading; for in-memory input, validate the bounded data directly.
If Settings does not expose the shortcut or the signing environment fails to
register App Intents, use the Files importer. Reload saved battery history or
reopen the page after running the action.

## Measurements

- Optional current registry readings use the existing PowerMonitor snapshot
  (cycle count, design and maximum capacity, and maximum/design ratio).
  These may be absent on a physical device and are not merged into daily log
  history. The ratio is not Apple's reported health percentage.


- Reported health percentage, cycles, NCC, raw capacity, design, min/max FCC and
  NCC, Qmax and its min/max and calibration cycle are shown separately. NCC /
  reported MaximumFCC, NCC / design, raw / design and NCC minus design are
  distinct calculations; missing inputs stay unknown and ratios are not capped.
- Daily trend charts show dated NCC, raw maximum capacity, health and cycles.
  SOC range bars require both valid ordered bounds. Missing days are not inferred.
- Raw weighted/chemical Ra and all available 15 Ra table entries are displayed
  without unverified gauge-specific scaling or universal health thresholds.
- Gauge lifetime pack voltage/current extrema, average/max/min temperature,
  sample count, total operating time, ChemID, firmware and kiosk high-SOC days
  are available when present. Temperature and operating time remain raw rather
  than guessing scale or units. Signed current is preserved; independently
  reported maximum voltage/current are not multiplied into alleged observed watts.
- Manufacturing week, serial-change and unexpected-power-off indicators and
  19 safety counters are reported, not verdicts about authenticity or safety.
  Counter sums are for observed fields only, with explicit coverage.
- All selected numeric fields and their missing/conflicting state are available
  via the raw view and versioned JSON / stable-column CSV export. This is an
  explicit allowlist, not an unrestricted dump of personal Analytics contents.

## Data handling

Only selected numeric fields, dates and conflict keys are archived in Application
Support. The optional Files bookmark is stored separately; both use atomic,
protected writes and backup exclusion. No original log is persisted by WattTrace,
and no network upload occurs. Copying and exporting are explicit user actions.
Clearing the archive does not delete original logs or charging sessions.
Disconnecting forgets the folder bookmark; system permission can also be revoked
in iOS settings. A connected folder can repopulate a cleared archive.

## Validation

Foundation-only synthetic regression tests run in scripts/test-soc-analysis.sh:
date and numeric validation, missing/zero distinctions, aliases, signed/raw
values, capacity ratios, safety coverage, SOC bounds, same-day enrichment,
conflicts, persistence, CSV/JSON and nonrecursive folder filtering. Full Xcode
build runs in the existing CI. Real Analytics fixtures, field units/semantics,
Files access/revocation and LCSign sideloading still require device validation.

## License and attribution

WattTrace is an independent Apache-2.0 derivative of MiniWatts. LICENSE and
NOTICE preserve the upstream copyright and MIT attribution for incorporated
ChargeSpeed material. BattLab (GPL-3.0) and Batsie are acknowledged as reference
projects only. Neither BattLab nor hotd0g code is incorporated. The application
contains matching copies of LICENSE and NOTICE, readable offline in Settings →
About → Open-source licenses. The unsigned IPA verification checks both files
against the repository texts. No new signing entitlement or share extension
is required by the Shortcuts action.

## v0.0.14 daily refresh

Once a user has connected a Files folder, a separate opt-in switch requests a daily check at a preferred hour (08:00 by default). iOS determines actual delivery. An overdue check can also run when the app opens; at most one automatic attempt per local day. Each automatic attempt checks at most three previously unimported filename dates, using the existing bounded parser and archive. Manual refresh still checks up to 45 files and can enrich existing dates. Turning the switch off or disconnecting stops pending requests. If a folder/provider or protected local archive is inaccessible in the background, use the manual refresh. The source is not the protected system Analytics directory, and scheduling, access and log generation are not guaranteed. Only import logs from one device into this archive; Apple Watch diagnostic reports are stored separately and are not treated as historical Analytics records.
