// SPDX-License-Identifier: Apache-2.0
import Foundation

nonisolated enum BatteryHealthExport {
    enum Format: String, CaseIterable, Identifiable, Sendable {
        case csv, json
        var id: Self { self }
    }

    static func encode(_ archive: BatteryHealthArchive, format: Format) throws -> Data {
        guard archive.isValid else { throw BatteryHealthStore.StoreError.invalidArchive }
        if format == .json {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return try encoder.encode(archive)
        }
        let keys = BatteryHealthMetric.allowedKeys.sorted()
        let header = ["log_date"] + keys + ["ncc_to_reported_max_fcc_percent", "ncc_to_design_percent",
                    "raw_to_design_percent", "ncc_minus_design_mah", "safety_reported_sum",
                    "safety_fields_available", "conflicting_keys"]
        func cell(_ number: Double?) -> String { number.map { String($0) } ?? "" }
        let rows = archive.records.map { record -> String in
            var values = [record.day] + keys.map { cell(record.values[$0]) }
            values += [cell(record.reportedPeakRatio), cell(record.designRatio),
                       cell(record.rawDesignRatio), cell(record.designDelta),
                       cell(record.reportedSafetyTotal), String(record.safetyCoverage),
                       record.conflictingKeys.sorted().joined(separator: ";")]
            // All columns are numeric, canonical dates or fixed allowlist names.
            return values.joined(separator: ",")
        }
        return Data(("\u{FEFF}" + ([header.joined(separator: ",")] + rows).joined(separator: "\r\n") + "\r\n").utf8)
    }
}
