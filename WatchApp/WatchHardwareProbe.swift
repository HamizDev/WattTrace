import Foundation
import CoreFoundation

/// A dedicated actor owns the Watch process's single IOKit and HID clients.
/// No sensor calls execute on the main actor. Simulator readings are omitted so
/// the Mac's battery cannot be attributed to an Apple Watch.
actor WatchHardwareProbe {
    struct Result: Sendable {
        let telemetry: WatchHardwareTelemetry
        let diagnostics: [WatchDiagnosticReading]
        let powerSourceCount: Int
    }

    private var initialized = false
    private var battery: IOKitBattery?
    private var sensors: HIDSensors?
    private var lastScan: Date?

    func read(rescan: Bool) -> Result {
        #if targetEnvironment(simulator)
        return Result(telemetry: WatchTelemetryDecoder.decode(registry: nil, sensors: [],
                                                             thermalPressure: .unknown,
                                                             hidAvailable: false, serviceCount: 0),
                      diagnostics: [], powerSourceCount: 0)
        #else
        if !initialized {
            initialized = true
            battery = IOKitBattery()
            sensors = HIDSensors()
            lastScan = .now
        } else if rescan || lastScan.map({ Date().timeIntervalSince($0) >= 60 }) != false {
            sensors?.rescan()
            lastScan = .now
        }
        let primary = battery?.readRegistryProperties()
        let hasPrimaryFields = primary.map { values in
            WatchTelemetryDecoder.registryKeys.contains { values[$0] != nil }
        } ?? false
        // Some OS/device combinations expose the same gauge fields on AppleSmartBattery.
        // Select one registry object; do not combine properties from separate services.
        let registry = hasPrimaryFields ? primary : (battery?.readRegistryProperties(className: "AppleSmartBattery") ?? primary)
        let sources = battery?.readPowerSources() ?? []
        // Accept only an explicitly identified internal battery, never an accessory.
        let internalSources = sources.filter { ($0["Type"] as? String) == "InternalBattery" }
        let internalBattery = internalSources.count == 1 ? internalSources.first : nil
        let readings = sensors?.read() ?? []
        let pressure: WatchThermalPressure
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: pressure = .nominal
        case .fair: pressure = .fair
        case .serious: pressure = .serious
        case .critical: pressure = .critical
        @unknown default: pressure = .unknown
        }
        let telemetry = WatchTelemetryDecoder.decode(registry: registry, sensors: readings,
                                                     thermalPressure: pressure,
                                                     powerSource: internalBattery,
                                                     hidAvailable: sensors != nil,
                                                     serviceCount: sensors?.serviceCount ?? 0)
        // Only the numeric allowlist and the vendor sensor pages are shown. No
        // battery serial numbers, arbitrary registry values, or full HID inventory.
        func numericRows(_ dictionary: [String: Any]?, keys: [String], source: String) -> [WatchDiagnosticReading] {
            keys.compactMap { key in
                guard let number = dictionary?[key] as? NSNumber,
                      CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite else { return nil }
                return WatchDiagnosticReading(id: "\(source)-\(key)", name: "\(source) · \(key)",
                                              value: number.stringValue, isZero: number.doubleValue == 0)
            }
        }
        let fields = numericRows(primary, keys: WatchTelemetryDecoder.registryKeys, source: "IOPMPowerSource")
            + numericRows(battery?.readRegistryProperties(className: "AppleSmartBattery"),
                          keys: WatchTelemetryDecoder.registryKeys, source: "AppleSmartBattery")
        let iops = numericRows(internalBattery,
                               keys: WatchTelemetryDecoder.registryKeys + ["Current Capacity", "Max Capacity",
                                     "Amperage", "Time to Full Charge", "Time to Empty"],
                               source: "IOPS")
        let raw = readings.map { reading in
            WatchDiagnosticReading(id: "hid-\(reading.index)",
                                   name: "HID · \(String(reading.name.prefix(100)))" + (reading.key.isEmpty ? "" : " · \(reading.key)"),
                                   value: reading.formatted, isZero: reading.value == 0)
        }
        return Result(telemetry: telemetry, diagnostics: fields + iops + raw, powerSourceCount: sources.count)
        #endif
    }
}
