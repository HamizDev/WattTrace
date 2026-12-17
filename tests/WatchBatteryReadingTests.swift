import Foundation

enum WatchBatteryReadingTests {
    static func run() throws {
        precondition(WatchBatteryReading.percent(from: -1) == nil)
        precondition(WatchBatteryReading.percent(from: .nan) == nil)
        precondition(WatchBatteryReading.percent(from: 1.01) == nil)
        precondition(WatchBatteryReading.percent(from: 0) == 0)
        precondition(WatchBatteryReading.percent(from: 1) == 100)
        precondition(WatchBatteryReading.percent(from: 0.58) == 58)
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        func reading(_ seconds: TimeInterval, percent: Int? = 50,
                     state: WatchChargeState = .charging) -> WatchBatteryReading {
            WatchBatteryReading(capturedAt: start.addingTimeInterval(seconds),
                                batteryPercent: percent, state: state,
                                model: "Apple Watch", systemVersion: "11.0")
        }
        let missing = reading(0, percent: nil, state: .unknown)
        let zero = reading(1, percent: 0, state: .unplugged)
        precondition(WatchBatteryReading.decode(missing.encoded()) == missing)
        precondition(WatchBatteryReading.decode(zero.encoded()) == zero)
        precondition(reading(0, percent: 101).encoded() == nil)
        let invalid = try JSONEncoder().encode(reading(0, percent: -1))
        precondition(WatchBatteryReading.decode(invalid) == nil)
        precondition(WatchBatteryReading.decode(Data(repeating: 0, count: 20_000)) == nil)
        precondition(missing.isFresh(at: start.addingTimeInterval(300)))
        precondition(!missing.isFresh(at: start.addingTimeInterval(301)))
        precondition(!missing.isFresh(at: start.addingTimeInterval(-61)))
        precondition(reading(0).sameBatteryState(as: reading(60)))
        precondition(!reading(0).sameBatteryState(as: reading(60, state: .full)))
        var history = WatchBatteryHistory()
        let newest = reading(30)
        precondition(history.record(newest))
        precondition(history.record(zero))
        precondition(!history.record(newest))
        precondition(history.latest == newest && history.readings.count == 2)
        for i in 1...510 { history.record(reading(Double(i * 60))) }
        precondition(history.readings.count == WatchBatteryHistory.limit)
        precondition(history.latest?.capturedAt == start.addingTimeInterval(30_600))
        precondition(!history.record(missing))
        let restored = WatchBatteryHistory.restored(from: try JSONEncoder().encode(history))
        precondition(restored == history)
        precondition(WatchBatteryHistory.restored(from: Data([0, 1, 2])).readings.isEmpty)
        let unavailable = WatchTelemetryDecoder.decode(registry: nil, sensors: [], thermalPressure: .unknown,
                                                         hidAvailable: false, serviceCount: 0)
        precondition(unavailable.isValid && unavailable.battery == nil && unavailable.health == nil)
        func decode(_ registry: [String: Any], _ sensors: [HIDSensors.Reading] = []) -> WatchHardwareTelemetry {
            WatchTelemetryDecoder.decode(registry: registry, sensors: sensors, thermalPressure: .nominal,
                                         hidAvailable: !sensors.isEmpty, serviceCount: sensors.count)
        }
        let measured = decode(["Voltage": 3990, "InstantAmperage": 125, "Temperature": 3270,
                               "CycleCount": 108, "DesignCapacity": 350, "AppleRawMaxCapacity": 315,
                               "MaximumCapacityPercent": 91])
        precondition(measured.isValid)
        precondition(abs((measured.battery?.watts ?? -100) - 0.49875) < 0.000001)
        precondition(measured.batteryTemperature?.celsius == 32.7)
        precondition(measured.health?.cycleCount == 108)
        precondition(measured.health?.capacityRatio == 90 && measured.health?.reportedPercent == 91)
        precondition(decode(["Voltage": 4000, "InstantAmperage": NSNumber(value: UInt32.max - 124)]).battery?.current == -0.125)
        precondition(decode(["Voltage": 4000, "InstantAmperage": NSNumber(value: UInt64.max - 124)]).battery?.current == -0.125)
        precondition(decode(["Voltage": 4000, "InstantAmperage": 0]).battery?.watts == 0)
        precondition(decode(["Voltage": 0, "InstantAmperage": true, "Temperature": 0, "MaxCapacity": 100]).battery == nil)
        let current = HIDSensors.Reading(name: "battery current", kind: .current, value: 0.1, index: 1)
        let voltage = HIDSensors.Reading(name: "battery voltage", kind: .voltage, value: 4.1, index: 2)
        let calibrated = HIDSensors.Reading(name: "PMU tcal", kind: .temperature, value: 80, index: 3)
        let chip = HIDSensors.Reading(name: "PMU tdie1", kind: .temperature, value: 42, index: 4)
        precondition(decode(["Voltage": 4000], [current]).battery?.watts == nil)
        let hid = decode(["Voltage": 4000], [current, voltage, calibrated, chip])
        precondition(hid.battery?.source == .hid && abs((hid.battery?.watts ?? 0) - 0.41) < 0.000001)
        precondition(hid.chipTemperature?.celsius == 42)
        let conflicting = HIDSensors.Reading(name: "battery current", kind: .current, value: 0.2, index: 5)
        precondition(decode([:], [current, conflicting, voltage]).battery?.watts == nil)
        let series = [reading(0, percent: 40), reading(60, percent: 41), reading(120, percent: 42), reading(180, percent: 43)]
        let estimate = WatchChargeEstimate.estimate(from: series)
        precondition(estimate?.secondsRemaining == 3420 && estimate?.percentPerHour == 60)
        precondition(WatchChargeEstimate.estimate(from: Array(series.prefix(2))) == nil)
        precondition(WatchChargeEstimate.estimate(from: series + [reading(400, percent: 44)]) == nil)
        precondition(WatchChargeEstimate.estimate(from: series + [reading(240, percent: 43, state: .unplugged)]) == nil)
        precondition(WatchChargeEstimate.estimate(from: series + (1...6).map { reading(Double(180 + $0 * 60), percent: 43) }) == nil)
        let expanded = WatchBatteryReading(capturedAt: start, batteryPercent: 43, state: .charging,
                                           model: "Apple Watch", systemVersion: "11.0", telemetry: measured,
                                           estimate: estimate, captureMode: .background)
        precondition(WatchBatteryReading.decode(expanded.encoded()) == expanded)
        let iops = WatchTelemetryDecoder.decode(registry: ["Voltage": 4000], sensors: [],
            thermalPressure: .nominal, powerSource: ["Voltage": 4100, "InstantAmperage": 100, "Max Capacity": 100],
            hidAvailable: false, serviceCount: 0)
        precondition(iops.battery?.source == .iops)
        precondition(abs((iops.battery?.watts ?? 0) - 0.41) < 0.000001)
        precondition(iops.health == nil)
        let rows = (0..<91).map { WatchDiagnosticReading(id: "hid-\($0)", name: "Sensor \($0)", value: "0.000 A", isZero: true) }
        let report = WatchDiagnosticReport(id: UUID(), capturedAt: start, state: .charging, batteryPercent: 43,
            model: "Watch", systemVersion: "11.0", registryReadable: true, hidAvailable: true,
            serviceCount: 93, sensorCount: 91, powerSourceCount: 1, totalRows: 91, rows: rows)
        precondition(WatchDiagnosticReport.decode(report.encoded()) == report)
        precondition(report.text.contains("Sensor 90") && report.text.contains("Raw rows: 91/91"))
        precondition(WatchDiagnosticReport.decode(Data(repeating: 0, count: WatchDiagnosticReport.maxBytes + 1)) == nil)
        print("Watch telemetry, source pairing, signed units, temperature filtering, health and charging forecast checks passed")
        print("Watch payload, unknown/zero, freshness, deduplication, history regression checks passed")
    }
}
