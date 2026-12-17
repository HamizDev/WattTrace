import Foundation

nonisolated enum WatchChargeState: String, Codable, Hashable, Sendable {
    case unknown, unplugged, charging, full
}

/// Battery observations retain their source and any available hardware telemetry.
nonisolated struct WatchBatteryReading: Codable, Hashable, Identifiable, Sendable {
    static let payloadKey = "watttrace.watchBattery.v1"
    let id: UUID
    let capturedAt: Date
    let batteryPercent: Int?
    let state: WatchChargeState
    let model: String
    let systemVersion: String
    let telemetry: WatchHardwareTelemetry?
    let estimate: WatchChargeEstimate?
    let captureMode: WatchCaptureMode?

    init(id: UUID = UUID(), capturedAt: Date = .now, batteryPercent: Int?,
         state: WatchChargeState, model: String, systemVersion: String,
         telemetry: WatchHardwareTelemetry? = nil, estimate: WatchChargeEstimate? = nil,
         captureMode: WatchCaptureMode? = nil) {
        self.id = id
        self.capturedAt = capturedAt
        self.batteryPercent = batteryPercent
        self.state = state
        self.model = model
        self.systemVersion = systemVersion
        self.telemetry = telemetry
        self.estimate = estimate
        self.captureMode = captureMode
    }

    static func percent(from level: Float) -> Int? {
        guard level.isFinite, (0...1).contains(level) else { return nil }
        return Int((Double(level) * 100).rounded())
    }

    var isValid: Bool {
        capturedAt.timeIntervalSince1970.isFinite
            && (batteryPercent.map { (0...100).contains($0) } ?? true)
            && model.count <= 80 && systemVersion.count <= 80
            && (telemetry.map(\.isValid) ?? true)
            && (estimate.map { $0.isValid && $0.percent == batteryPercent && state == .charging } ?? true)
    }

    func isFresh(at date: Date = .now) -> Bool {
        let age = date.timeIntervalSince(capturedAt)
        return age >= -60 && age <= 300
    }

    func sameBatteryState(as other: Self) -> Bool {
        batteryPercent == other.batteryPercent && state == other.state
    }

    func encoded() -> Data? {
        guard isValid else { return nil }
        return try? JSONEncoder().encode(self)
    }

    static func decode(_ data: Data?) -> Self? {
        guard let data, data.count <= 16_384,
              let reading = try? JSONDecoder().decode(Self.self, from: data),
              reading.isValid else { return nil }
        return reading
    }
}

/// Context, immediate messages and queued delivery may carry the same reading.
/// Old queued observations must not replace a newer observation.
nonisolated struct WatchBatteryHistory: Codable, Hashable, Sendable {
    static let limit = 500
    private(set) var readings: [WatchBatteryReading] = []
    var latest: WatchBatteryReading? { readings.last }

    @discardableResult
    mutating func record(_ reading: WatchBatteryReading) -> Bool {
        guard reading.isValid, !readings.contains(where: { $0.id == reading.id }) else { return false }
        if readings.count >= Self.limit, let first = readings.first,
           reading.capturedAt < first.capturedAt { return false }
        readings.append(reading)
        readings.sort {
            if $0.capturedAt == $1.capturedAt { return $0.id.uuidString < $1.id.uuidString }
            return $0.capturedAt < $1.capturedAt
        }
        if readings.count > Self.limit { readings.removeFirst(readings.count - Self.limit) }
        return true
    }

    static func restored(from data: Data?) -> Self {
        guard let data, data.count <= 2_000_000,
              let decoded = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        var result = Self()
        for reading in decoded.readings { result.record(reading) }
        return result
    }
}

 
/// Explicitly requested snapshots travel separately from continuous battery history.
nonisolated struct WatchDiagnosticReading: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let value: String
    let isZero: Bool
}

nonisolated struct WatchDiagnosticReport: Codable, Identifiable, Hashable, Sendable {
    static let payloadKey = "watttrace.watchDiagnostics.v1"
    static let limit = 512
    static let maxBytes = 128 * 1024
    let id: UUID
    let capturedAt: Date
    let state: WatchChargeState
    let batteryPercent: Int?
    let model: String
    let systemVersion: String
    let registryReadable: Bool
    let hidAvailable: Bool
    let serviceCount: Int
    let sensorCount: Int
    let powerSourceCount: Int
    let totalRows: Int
    let rows: [WatchDiagnosticReading]

    var isValid: Bool {
        capturedAt.timeIntervalSince1970.isFinite
        && (batteryPercent.map { (0...100).contains($0) } ?? true)
        && model.count <= 80 && systemVersion.count <= 80
        && (0...10_000).contains(serviceCount)
        && (0...serviceCount).contains(sensorCount)
        && (0...100).contains(powerSourceCount)
        && totalRows >= rows.count && rows.count <= Self.limit
        && rows.allSatisfy { $0.id.count <= 160 && $0.name.count <= 160 && $0.value.count <= 80 }
        && Set(rows.map(\.id)).count == rows.count
    }

    func encoded() -> Data? {
        guard isValid, let data = try? JSONEncoder().encode(self), data.count <= Self.maxBytes else { return nil }
        return data
    }

    static func decode(_ data: Data?) -> Self? {
        guard let data, data.count <= maxBytes,
              let report = try? JSONDecoder().decode(Self.self, from: data), report.isValid else { return nil }
        return report
    }

    var text: String {
        let headers = [
            "WattTrace Apple Watch sensor diagnostics",
            "Captured: \(ISO8601DateFormatter().string(from: capturedAt))",
            "Model: \(model); watchOS: \(systemVersion)",
            "State: \(state.rawValue); battery: \(batteryPercent.map(String.init) ?? "unknown")%",
            "Registry: \(registryReadable); IOPS sources: \(powerSourceCount)",
            "HID: \(hidAvailable); services: \(serviceCount); readings: \(sensorCount)",
            "Raw rows: \(rows.count)/\(totalRows)",
            "Zero readings are retained; unnamed rails are not battery/charger measurements."
        ]
        return (headers + rows.map { "\($0.name): \($0.value)" }).joined(separator: "\n") + "\n"
    }
}

