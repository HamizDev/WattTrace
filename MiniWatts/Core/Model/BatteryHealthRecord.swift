// SPDX-License-Identifier: Apache-2.0
import Foundation

/// An allowlist of numeric daily Analytics fields, not a live sensor schema.
/// The log keys are Apple's implementation details and can change by OS.
nonisolated enum BatteryHealthMetric: String, CaseIterable, Codable, Sendable {
    case cycles = "CycleCount"
    case design = "DesignCapacity"
    case nominal = "NominalChargeCapacity"
    case rawMax = "AppleRawMaxCapacity"
    case systemHealth = "MaximumCapacityPercent"
    case maximumFCC = "MaximumFCC"
    case minimumFCC = "MinimumFCC"
    case nccMax = "NCCMax"
    case nccMin = "NCCMin"
    case qmax = "QmaxCell0"
    case maximumQmax = "MaximumQmax"
    case minimumQmax = "MinimumQmax"
    case qmaxCycle = "CycleCountLastQmax"
    case weightedRa = "WeightedRa"
    case chemicalWeightedRa = "ChemicalWeightedRa"
    case manufactureWeek = "WeekMfd"
    case serialChanged = "BatterySerialChanged"
    case unexpectedPowerOff = "LifetimeUPOCount"
    case minimumSOC = "DailyMinSoc"
    case maximumSOC = "DailyMaxSoc"
    case chemID = "ChemID"
    case gaugeFirmware = "GasGaugeFirmwareVersion"
    case kioskHighSOCDays = "KioskModeHighSocDays"
    case maximumVoltage = "MaximumPackVoltage"
    case minimumVoltage = "MinimumPackVoltage"
    case maximumChargeCurrent = "MaximumChargeCurrent"
    case maximumDischargeCurrent = "MaximumDischargeCurrent"
    case averageTemperature = "AverageTemperature"
    case maximumTemperature = "MaximumTemperature"
    case minimumTemperature = "MinimumTemperature"
    case totalOperatingTime = "TotalOperatingTime"
    case temperatureSamples = "TemperatureSamples"

    static let raKeys = (1...15).map { "RaTable_\($0)" }
    static let safetyKeys = (0...18).map { "SafetyEvent\($0)" }
    static let allowedKeys = Set(allCases.map(\.rawValue) + raKeys + safetyKeys)
    static let coreKeys: Set<String> = [
        cycles.rawValue, nominal.rawValue, rawMax.rawValue, systemHealth.rawValue,
        design.rawValue, qmax.rawValue, weightedRa.rawValue
    ]

    static func accepts(_ value: Double, key: String) -> Bool {
        guard allowedKeys.contains(key), value.isFinite, abs(value) <= 1_000_000_000 else {
            return false
        }
        // Temperature encoding is not established for every gauge. Keep
        // the signed original numeric value; do not guess Celsius scaling.
        switch key {
        case averageTemperature.rawValue, maximumTemperature.rawValue, minimumTemperature.rawValue:
            return abs(value) <= 100_000
        case maximumChargeCurrent.rawValue, maximumDischargeCurrent.rawValue:
            return abs(value) <= 1_000_000 && value.rounded() == value
        default:
            guard value >= 0 else { return false }
        }
        switch key {
        case systemHealth.rawValue:
            return value <= 200
        case minimumSOC.rawValue, maximumSOC.rawValue:
            return value <= 100
        case design.rawValue, nominal.rawValue, rawMax.rawValue, maximumFCC.rawValue,
             minimumFCC.rawValue, nccMax.rawValue, nccMin.rawValue,
             qmax.rawValue, maximumQmax.rawValue, minimumQmax.rawValue:
            return value > 0 && value <= 100_000
        default:
            return value.rounded() == value
        }
    }
}

/// Only the observation date and selected battery fields persist. No raw log,
/// file path, hardware identifier, or device serial number is retained.
nonisolated struct BatteryHealthRecord: Codable, Equatable, Identifiable, Sendable {
    let day: String
    let values: [String: Double]
    let conflictingKeys: [String]
    var id: String { day }

    subscript(_ metric: BatteryHealthMetric) -> Double? { values[metric.rawValue] }

    /// The denominator is the reported MaximumFCC, not inferred design
    /// capacity or a fabricated historical maximum. Do not clamp to 100%.
    var reportedPeakRatio: Double? {
        guard let nominal = self[.nominal], let peak = self[.maximumFCC], peak > 0 else { return nil }
        return nominal / peak * 100
    }

    var designRatio: Double? {
        guard let nominal = self[.nominal], let design = self[.design], design > 0 else { return nil }
        return nominal / design * 100
    }

    var rawDesignRatio: Double? {
        guard let raw = self[.rawMax], let design = self[.design], design > 0 else { return nil }
        return raw / design * 100
    }

    var designDelta: Double? {
        guard let nominal = self[.nominal], let design = self[.design] else { return nil }
        return nominal - design
    }

    var safetyCoverage: Int { BatteryHealthMetric.safetyKeys.filter { values[$0] != nil }.count }

    /// The total is for available fields only. No absent counter becomes zero.
    var reportedSafetyTotal: Double? {
        let counters = BatteryHealthMetric.safetyKeys.compactMap { values[$0] }
        return counters.isEmpty ? nil : counters.reduce(0, +)
    }

    var socRange: ClosedRange<Double>? {
        guard let low = self[.minimumSOC], let high = self[.maximumSOC], low <= high else { return nil }
        return low...high
    }

    var date: Date? { Self.parseDay(day) }

    static func parseDay(_ text: String) -> Date? {
        guard text.utf8.count == 10, text.range(of: #"^\d{4}-\d{2}-\d{2}$"#,
                                                options: .regularExpression) != nil else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        guard let date = formatter.date(from: text), formatter.string(from: date) == text else { return nil }
        return date
    }

    var isValid: Bool {
        date != nil &&
        !BatteryHealthMetric.coreKeys.isDisjoint(with: values.keys) &&
        values.allSatisfy { BatteryHealthMetric.accepts($0.value, key: $0.key) } &&
        conflictingKeys.allSatisfy { BatteryHealthMetric.allowedKeys.contains($0) && values[$0] == nil } &&
        Set(conflictingKeys).count == conflictingKeys.count
    }
}

nonisolated struct BatteryHealthArchive: Codable, Equatable, Sendable {
    static let currentSchema = 1
    static let maximumRecords = 730

    var schemaVersion = BatteryHealthArchive.currentSchema
    private(set) var records: [BatteryHealthRecord] = []

    enum Insertion: Equatable, Sendable { case added, enriched, duplicate, conflict, full }

    mutating func insert(_ record: BatteryHealthRecord) -> Insertion {
        if let index = records.firstIndex(where: { $0.day == record.day }) {
            let existing = records[index]
            if existing == record { return .duplicate }
            // A parser upgrade or another copy may reveal additional fields.
            // Never replace an already observed value or resurrect a conflict.
            for (key, value) in record.values {
                if let old = existing.values[key], old != value { return .conflict }
                if existing.conflictingKeys.contains(key) { return .conflict }
            }
            if record.conflictingKeys.contains(where: { existing.values[$0] != nil }) { return .conflict }
            let values = existing.values.merging(record.values) { old, _ in old }
            let conflicts = Array(Set(existing.conflictingKeys + record.conflictingKeys)).sorted()
            let merged = BatteryHealthRecord(day: record.day, values: values, conflictingKeys: conflicts)
            if merged == existing { return .duplicate }
            records[index] = merged
            return .enriched
        }
        guard records.count < Self.maximumRecords else { return .full }
        records.append(record)
        records.sort { $0.day < $1.day }
        return .added
    }

    var isValid: Bool {
        schemaVersion == Self.currentSchema &&
        records.count <= Self.maximumRecords &&
        records.allSatisfy(\.isValid) &&
        records.map(\.day) == Array(Set(records.map(\.day))).sorted()
    }
}
