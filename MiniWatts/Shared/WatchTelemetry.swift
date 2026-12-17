import CoreFoundation
import Foundation

nonisolated enum WatchCaptureMode: String, Codable, Hashable, Sendable {
    case foreground, background
}

nonisolated enum WatchHardwareSource: String, Codable, Hashable, Sendable {
    case registry, hid, iops
}

nonisolated enum WatchThermalPressure: String, Codable, Hashable, Sendable {
    case nominal, fair, serious, critical, unknown
}

/// A single observed rail. Fields never borrow voltage or current from another source.
nonisolated struct WatchPowerRail: Codable, Hashable, Sendable {
    let voltage: Double?
    let current: Double?
    let source: WatchHardwareSource

    var watts: Double? {
        guard let voltage, let current else { return nil }
        return voltage * current
    }

    var isValid: Bool {
        (voltage != nil || current != nil)
            && (voltage.map { $0.isFinite && (0.5...30).contains($0) } ?? true)
            && (current.map { $0.isFinite && (-10...10).contains($0) } ?? true)
    }
}

nonisolated struct WatchTemperatureReading: Codable, Hashable, Sendable {
    let celsius: Double
    let source: WatchHardwareSource

    var isValid: Bool {
        celsius.isFinite && (-40...150).contains(celsius) && celsius != 0
    }
}

nonisolated enum WatchCapacitySource: String, Codable, Hashable, Sendable {
    case rawMaximum, nominal
}

nonisolated struct WatchBatteryHealth: Codable, Hashable, Sendable {
    let cycleCount: Int?
    let designCapacity: Int?
    let maximumCapacity: Int?
    let capacitySource: WatchCapacitySource?
    let reportedPercent: Int?

    /// The gauge's maximum/design ratio, separate from an Apple-reported percentage.
    var capacityRatio: Double? {
        guard let maximumCapacity, let designCapacity, designCapacity > 0 else { return nil }
        return Double(maximumCapacity) / Double(designCapacity) * 100
    }

    var isValid: Bool {
        (cycleCount.map { (0...100_000).contains($0) } ?? true)
            && (designCapacity.map { (1...100_000).contains($0) } ?? true)
            && (maximumCapacity.map { (1...100_000).contains($0) } ?? true)
            && ((maximumCapacity == nil) == (capacitySource == nil))
            && (reportedPercent.map { (1...100).contains($0) } ?? true)
    }
}

/// Only bounded numeric summaries cross WatchConnectivity; no registry dump or device identifiers.
nonisolated struct WatchHardwareTelemetry: Codable, Hashable, Sendable {
    let battery: WatchPowerRail?
    let input: WatchPowerRail?
    let batteryTemperature: WatchTemperatureReading?
    let chipTemperature: WatchTemperatureReading?
    let health: WatchBatteryHealth?
    let thermalPressure: WatchThermalPressure
    let registryReadable: Bool
    let hidAvailable: Bool
    let serviceCount: Int
    let validSensorCount: Int

    var isValid: Bool {
        (battery.map(\.isValid) ?? true) && (input.map(\.isValid) ?? true)
            && (batteryTemperature.map(\.isValid) ?? true)
            && (chipTemperature.map(\.isValid) ?? true)
            && (health.map(\.isValid) ?? true)
            && (0...10_000).contains(serviceCount)
            && (0...serviceCount).contains(validSensorCount)
    }
}

/// The existing battery registry and HID transports are reused on the Watch.
/// Registry field units follow IOKit's existing battery convention. All accepted readings
/// are provisional until checked against Series 10 fixtures. Unnamed rails remain diagnostics.
nonisolated enum WatchTelemetryDecoder {
    static let registryKeys = [
        "Voltage", "InstantAmperage", "Temperature", "CycleCount",
        "DesignCapacity", "AppleRawMaxCapacity", "NominalChargeCapacity",
        "MaximumCapacityPercent"
    ]

    static func decode(registry: [String: Any]?, sensors: [HIDSensors.Reading],
                       thermalPressure: WatchThermalPressure, powerSource: [String: Any]? = nil, hidAvailable: Bool,
                       serviceCount: Int) -> WatchHardwareTelemetry {
        let values = registry ?? [:]
        let registryRail = rail(
            voltage: integer(values["Voltage"], in: 2_000...5_500).map { Double($0) / 1_000 },
            current: signedMilliamps(values["InstantAmperage"]).map { Double($0) / 1_000 },
            source: .registry
        )
        // Prefer explicit descriptive names. The iPhone's SMC rail keys alone are
        // not evidence of their meaning on a Watch.
        let hidRail = rail(
            voltage: unique(sensors, kind: .voltage,
                            names: ["battery voltage", "battery rail voltage", "battery pack voltage"],
                            range: 2...5.5),
            current: unique(sensors, kind: .current,
                            names: ["battery current", "battery rail current", "battery pack current", "current into battery"],
                            range: -5...5),
            source: .hid
        )
        // IOPS capacity fields may be percentages; do not treat them as mAh.
        // Only explicit voltage and instantaneous current keys are candidates.
        let iopsRail = rail(
            voltage: integer(powerSource?["Voltage"], in: 2_000...5_500).map { Double($0) / 1_000 },
            current: signedMilliamps(powerSource?["InstantAmperage"]).map { Double($0) / 1_000 },
            source: .iops
        )
        let battery = [registryRail, iopsRail, hidRail].compactMap { $0 }.first { $0.watts != nil }
            ?? registryRail ?? iopsRail ?? hidRail

        let wireless = rail(
            voltage: unique(sensors, kind: .voltage, names: ["wireless input voltage"], range: 0.5...30),
            current: unique(sensors, kind: .current, names: ["wireless input current"], range: 0...10),
            source: .hid
        )
        let charger = rail(
            voltage: unique(sensors, kind: .voltage, names: ["charger input voltage"], range: 0.5...30),
            current: unique(sensors, kind: .current, names: ["charger input current"], range: 0...10),
            source: .hid
        )
        let input = [wireless, charger].compactMap { $0 }.first { $0.watts != nil }
            ?? wireless ?? charger

        let registryTemperature = integer(values["Temperature"], in: -4_000...15_000)
            .map { WatchTemperatureReading(celsius: Double($0) / 100, source: .registry) }
            .flatMap { $0.isValid ? $0 : nil }
        let temperatures = sensors.filter {
            $0.kind == .temperature && liveTemperature($0)
        }
        let batteryTemperatures = temperatures.filter { temperatureZone($0.name) == .battery }
        let chipTemperatures = temperatures.filter { temperatureZone($0.name) == .chip }
        let batteryTemperature = registryTemperature ?? median(batteryTemperatures.map(\.value))
            .map { WatchTemperatureReading(celsius: $0, source: .hid) }
        let chipTemperature = chipTemperatures.map(\.value).max()
            .map { WatchTemperatureReading(celsius: $0, source: .hid) }

        let rawCapacity = integer(values["AppleRawMaxCapacity"], in: 1...100_000)
        let nominalCapacity = integer(values["NominalChargeCapacity"], in: 1...100_000)
        let health = WatchBatteryHealth(
            cycleCount: integer(values["CycleCount"], in: 0...100_000),
            designCapacity: integer(values["DesignCapacity"], in: 1...100_000),
            maximumCapacity: rawCapacity ?? nominalCapacity,
            capacitySource: rawCapacity != nil ? .rawMaximum : (nominalCapacity != nil ? .nominal : nil),
            reportedPercent: integer(values["MaximumCapacityPercent"], in: 1...100)
        )
        let hasHealth = health.cycleCount != nil || health.designCapacity != nil
            || health.maximumCapacity != nil || health.reportedPercent != nil

        return WatchHardwareTelemetry(battery: battery, input: input,
                                      batteryTemperature: batteryTemperature, chipTemperature: chipTemperature,
                                      health: hasHealth ? health : nil, thermalPressure: thermalPressure,
                                      registryReadable: registry != nil, hidAvailable: hidAvailable,
                                      serviceCount: serviceCount, validSensorCount: sensors.count)
    }

    private static func rail(voltage: Double?, current: Double?, source: WatchHardwareSource) -> WatchPowerRail? {
        let value = WatchPowerRail(voltage: voltage, current: current, source: source)
        return value.isValid ? value : nil
    }

    private static func unique(_ sensors: [HIDSensors.Reading], kind: HIDSensors.Kind,
                               names: Set<String>, range: ClosedRange<Double>) -> Double? {
        let readings = sensors.filter {
            $0.kind == kind && names.contains($0.name.lowercased()) && range.contains($0.value)
        }
        // Duplicated services with the same reading are fine. Conflicting values or
        // more than one distinct physical key are ambiguous.
        guard let first = readings.first, readings.allSatisfy({
            $0.key == first.key && abs($0.value - first.value) < 0.001
        }) else { return nil }
        return first.value
    }

    private static func number(_ value: Any?) -> NSNumber? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number
    }

    private static func integer(_ value: Any?, in range: ClosedRange<Int>) -> Int? {
        guard let number = number(value) else { return nil }
        let scalar = number.doubleValue
        guard scalar.isFinite, scalar.rounded() == scalar,
              scalar >= Double(range.lowerBound), scalar <= Double(range.upperBound) else { return nil }
        return Int(scalar)
    }

    private static func signedMilliamps(_ value: Any?) -> Int? {
        guard let number = number(value), number.doubleValue.isFinite,
              number.doubleValue.rounded() == number.doubleValue else { return nil }
        let raw = number.int64Value
        let signed: Int64
        if raw >= Int64(Int32.min), raw <= Int64(Int32.max) {
            signed = raw
        } else if raw >= 0, raw <= Int64(UInt32.max) {
            signed = Int64(Int32(bitPattern: UInt32(raw)))
        } else {
            return nil
        }
        guard (-5_000...5_000).contains(signed) else { return nil }
        return Int(signed)
    }

    private enum TemperatureZone { case battery, chip, other }

    private static func temperatureZone(_ name: String) -> TemperatureZone {
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }
        func contains(_ prefixes: String...) -> Bool {
            words.contains { word in prefixes.contains { word.hasPrefix($0) } }
        }
        if contains("charger", "chg", "wireless", "coil", "radio", "nand", "display") { return .other }
        if contains("battery", "batt", "gauge") { return .battery }
        if contains("soc", "cpu", "gpu", "tdie", "die", "processor") { return .chip }
        return .other
    }

    private static func liveTemperature(_ reading: HIDSensors.Reading) -> Bool {
        let name = reading.name.lowercased()
        return reading.value != 0 && HIDSensors.plausibleCelsius.contains(reading.value)
            && !name.contains("tcal") && !(name.contains("tdev") && reading.value < -10)
    }

    private static func median(_ values: [Double]) -> Double? {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return nil }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}

/// Estimate based on observed charging level changes. No energy-capacity assumption or
/// iPhone-specific taper is used. Only consecutive observed charging samples contribute.
nonisolated struct WatchChargeEstimate: Codable, Hashable, Sendable {
    let percent: Int
    let measuredRise: Int
    let measuredSpan: TimeInterval
    let secondsRemaining: TimeInterval

    var percentPerHour: Double { Double(measuredRise) / measuredSpan * 3_600 }

    var isValid: Bool {
        (1..<100).contains(percent) && (1...99).contains(measuredRise)
            && measuredSpan.isFinite && (60...1_800).contains(measuredSpan)
            && secondsRemaining.isFinite && (1...86_400).contains(secondsRemaining)
    }

    static func estimate(from observations: [WatchBatteryReading]) -> WatchChargeEstimate? {
        guard let latest = observations.last, latest.state == .charging,
              let percent = latest.batteryPercent, (1..<100).contains(percent) else { return nil }
        var consecutive = [latest]
        var next = latest
        for previous in observations.dropLast().reversed() {
            let gap = next.capturedAt.timeIntervalSince(previous.capturedAt)
            guard previous.state == .charging, let previousLevel = previous.batteryPercent,
                  let nextLevel = next.batteryPercent, previousLevel <= nextLevel,
                  gap > 0, gap <= 120,
                  latest.capturedAt.timeIntervalSince(previous.capturedAt) <= 1_800 else { break }
            consecutive.append(previous)
            next = previous
        }
        let ordered = consecutive.reversed()
        let changes = zip(ordered, ordered.dropFirst()).compactMap { previous, current -> WatchBatteryReading? in
            guard let previousLevel = previous.batteryPercent, let currentLevel = current.batteryPercent,
                  currentLevel > previousLevel else { return nil }
            return current
        }
        guard let first = changes.first, let last = changes.last, changes.count >= 2,
              let firstLevel = first.batteryPercent, let lastLevel = last.batteryPercent,
              latest.capturedAt.timeIntervalSince(last.capturedAt) <= 300 else { return nil }
        let rise = lastLevel - firstLevel
        let span = last.capturedAt.timeIntervalSince(first.capturedAt)
        guard rise > 0, span >= 60 else { return nil }
        let remaining = Double(100 - percent) * span / Double(rise)
        let estimate = WatchChargeEstimate(percent: percent, measuredRise: rise,
                                           measuredSpan: span, secondsRemaining: remaining)
        return estimate.isValid ? estimate : nil
    }
}
