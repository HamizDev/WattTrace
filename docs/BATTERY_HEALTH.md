# Battery health / 电池健康（development）

## Scope

Devices → Battery health is a user-initiated, offline import of daily Apple Analytics
logs. It does not change PowerMonitor, HID, IOPMPowerSource, BatteryCenter, Watch,
Widgets, signing entitlements, or existing charging history. It does not request
a sandbox extension or automatically read system directories.

Implementation is original to WattTrace under its existing Apache-2.0 license.
BattLab inspired the feature scope; no BattLab or hotd0g implementation is included.

## Import

1. Settings → Privacy & Security → Analytics & Improvements → Analytics Data.
2. Select a daily Analytics log (enable Share iPhone Analytics if necessary).
3. Share it to Files, then select it from Devices → Battery health → Import Analytics logs.
4. Select up to 20 files per operation, up to 32 MiB each. Import logs from a
   **single device** only. The app cannot authenticate the source device; clear the
   battery archive before switching devices. Actual system log availability and
   Files import behavior require device validation.

The parser recognizes JSON objects, JSON arrays and newline-delimited JSON
containing numeric last_value_ battery fields. The dated metadata header is
preferred; an Analytics-YYYY-MM-DD filename is a fallback. An undated report
is rejected rather than assigned the current time. Conflicting values within a
file are omitted; conflicting same-date files preserve the existing observation.
Identical observations are deduplicated. At most 730 days are retained; further
distinct days are rejected until the user clears the archive.

## Interpretation

- MaximumCapacityPercent is the reported log health percentage, not a new
  measurement. NominalChargeCapacity, AppleRawMaxCapacity, DesignCapacity and
  MaximumFCC retain their separate meanings.
- NCC / reported MaximumFCC and NCC / reported design capacity are different
  ratios, shown without artificial clamping. Missing denominators remain unknown.
- Qmax is shown separately from NCC. No missing design capacity is inferred.
- WeightedRa, ChemicalWeightedRa and RaTable_1...15 are shown in raw log units
  pending gauge/model-specific verification of scaling; no universal good/bad
  threshold is applied.
- WeekMfd, BatterySerialChanged, LifetimeUPOCount and SafetyEvent0...18 are raw
  indicators, not conclusions about authenticity, manufacturing date or safety.
  Missing safety fields do not count as zero.
- Daily min/max SOC and NCC are historical aggregates. The chart uses dated
  points rather than interpolating missing days. Lifetime maxima for voltage and
  current are not multiplied into a purported observed peak wattage.
- The parser uses a conservative numeric allowlist; undocumented values,
  ambiguous formats, invalid values and fields not present stay unavailable.
  The field semantics and bounds are provisional pending real-device fixtures
  across OS releases and battery models.

## Data handling

The file chooser grants temporary access only to files the user selects.
The archive stores schema-versioned selected numeric battery fields, conflicts,
and log dates in Application Support, using an atomic protected write and
excluding its directory from backup on iOS. No raw logs, paths, hardware serial
numbers or unique device identifiers are persisted. There is no network upload.
Copying selected fields is explicit; the clipboard can be shared by the OS.
Clearing removes only this archive.

## Validation

Synthetic Foundation-only regression tests run as part of
scripts/test-soc-analysis.sh, including zero vs missing, invalid values, capacity
ratios above 100%, conflicting records, header/filename dates, date rejection,
deduplication, persistence and privacy allowlisting. A successful CI compile
does not establish device access, the accuracy of Apple's undocumented field
semantics, or successful sideloading. Validate with redacted real Analytics
samples before claiming support for a particular device or OS. Automatic access
is intentionally deferred.
