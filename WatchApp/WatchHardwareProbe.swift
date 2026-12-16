import Foundation

nonisolated struct WatchDiagnosticReading: Identifiable, Sendable {
    let id: String
    let name: String
    let value: String
}

/// A dedicated actor owns the Watch process's single IOKit and HID clients.
/// No sensor calls execute on the main actor. Simulator readings are omitted so
/// the Mac's battery cannot be attributed to an Apple Watch.
actor WatchHardwareProbe {
    struct Result: Sendable {
        let telemetry: WatchHardwareTelemetry
        let diagnostics: [WatchDiagnosticReading]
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
                      diagnostics: [])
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
                                                     hidAvailable: sensors != nil,
                                                     serviceCount: sensors?.serviceCount ?? 0)
        // Only the numeric allowlist and the vendor sensor pages are shown. No
        // battery serial numbers, arbitrary registry values, or full HID inventory.
        let fields = WatchTelemetryDecoder.registryKeys.compactMap { key -> WatchDiagnosticReading? in
            guard let number = registry?[key] as? NSNumber else { return nil }
            return WatchDiagnosticReading(id: "registry-\(key)", name: key, value: number.stringValue)
        }
        let raw = readings.prefix(64).map { reading in
            WatchDiagnosticReading(id: "hid-\(reading.id)",
                                   name: String(reading.name.prefix(80)) + (reading.key.isEmpty ? "" : " · \(reading.key)"),
                                   value: reading.formatted)
        }
        return Result(telemetry: telemetry, diagnostics: fields + raw)
        #endif
    }
}
