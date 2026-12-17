import Combine
import Foundation
import WatchKit
@preconcurrency import WatchConnectivity

/// A local archive survives phone disconnection, app suspension and a cold background launch.
private actor WatchHistoryArchive {
    private func fileURL() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("watttrace-watch-history-v1.json")
    }

    func load() -> WatchBatteryHistory {
        WatchBatteryHistory.restored(from: fileURL().flatMap { try? Data(contentsOf: $0) })
    }

    func save(_ history: WatchBatteryHistory) -> Bool {
        guard let url = fileURL() else { return false }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(history).write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}

@MainActor
final class WatchBatteryMonitor: NSObject, ObservableObject, WCSessionDelegate {
    static let refreshIdentifier = "watttrace.watchBatteryRefresh"
    private static let backgroundPreference = "watchBackgroundMonitoring"
    @Published private(set) var reading: WatchBatteryReading?
    @Published private(set) var history = WatchBatteryHistory()
    @Published private(set) var diagnostics: [WatchDiagnosticReading] = []
    @Published private(set) var diagnosticStatus: String?
    @Published private(set) var powerSourceCount = 0
    private var pendingDiagnostics: WatchDiagnosticReport?
    @Published private(set) var connected = false
    @Published private(set) var companionInstalled = false
    @Published private(set) var lastHandedOff: Date?
    @Published private(set) var handoffFailed = false
    @Published private(set) var storageAvailable = true
    @Published private(set) var isSampling = false
    @Published private(set) var backgroundEnabled = UserDefaults.standard.bool(forKey: WatchBatteryMonitor.backgroundPreference)
    @Published private(set) var backgroundScheduleFailed = false
    @Published private(set) var lastBackgroundSample: Date?

    private let hardware = WatchHardwareProbe()
    private let archive = WatchHistoryArchive()
    private var started = false
    private var foregroundActive = false
    private var backgroundSampling = false
    private var historyLoaded = false
    private var lastSent: WatchBatteryReading?
    private var schedulingID = UUID()

    func begin() async {
        foregroundActive = true
        WKInterfaceDevice.current().isBatteryMonitoringEnabled = true
        prepareSession()
        refreshConnection()
        if backgroundEnabled { scheduleNextRefresh() }
        await sample(force: true)
    }

    func leaveForeground(scheduleRefresh: Bool) {
        foregroundActive = false
        if !backgroundSampling { WKInterfaceDevice.current().isBatteryMonitoringEnabled = false }
        if scheduleRefresh && backgroundEnabled { scheduleNextRefresh() }
    }

    func setBackgroundEnabled(_ enabled: Bool) {
        backgroundEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.backgroundPreference)
        schedulingID = UUID()
        backgroundScheduleFailed = false
        if enabled { scheduleNextRefresh() }
    }

    /// watchOS chooses when (or whether) to run this refresh. The preference is
    /// checked again on delivery because an already scheduled task may still arrive.
    func backgroundRefresh() async {
        guard backgroundEnabled else { return }
        scheduleNextRefresh()
        guard !foregroundActive else { return }
        await sample(force: true, mode: .background)
    }

    private func scheduleNextRefresh() {
        let request = UUID()
        schedulingID = request
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: Date(timeIntervalSinceNow: 15 * 60),
            userInfo: Self.refreshIdentifier as NSString
        ) { [weak self] error in
            let failed = error != nil
            Task { @MainActor [weak self] in
                guard let self, self.backgroundEnabled, self.schedulingID == request else { return }
                self.backgroundScheduleFailed = failed
            }
        }
    }

    private func prepareSession() {
        guard WCSession.isSupported(), !started else { return }
        started = true
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func sample(force: Bool = false, mode: WatchCaptureMode = .foreground) async {
        guard !isSampling, (mode == .foreground ? foregroundActive : backgroundEnabled) else { return }
        isSampling = true
        if mode == .background {
            backgroundSampling = true
            WKInterfaceDevice.current().isBatteryMonitoringEnabled = true
        }
        defer {
            isSampling = false
            backgroundSampling = false
            if !foregroundActive { WKInterfaceDevice.current().isBatteryMonitoringEnabled = false }
        }
        prepareSession()
        if !historyLoaded {
            history = await archive.load()
            historyLoaded = true
            lastBackgroundSample = history.readings.last(where: { $0.captureMode == .background })?.capturedAt
        }
        guard !Task.isCancelled, (mode == .foreground ? foregroundActive : backgroundEnabled) else { return }

        let device = WKInterfaceDevice.current()
        let capturedAt = Date()
        let state: WatchChargeState
        switch device.batteryState {
        case .unknown: state = .unknown
        case .unplugged: state = .unplugged
        case .charging: state = .charging
        case .full: state = .full
        @unknown default: state = .unknown
        }
        let percent = WatchBatteryReading.percent(from: device.batteryLevel)
        let model = device.model
        let system = device.systemVersion
        let result = await hardware.read(rescan: force || reading?.state != state)
        guard !Task.isCancelled, (mode == .foreground ? foregroundActive : backgroundEnabled) else { return }

        let observation = WatchBatteryReading(capturedAt: capturedAt, batteryPercent: percent,
                                              state: state, model: model, systemVersion: system,
                                              telemetry: result.telemetry, captureMode: mode)
        let estimate = WatchChargeEstimate.estimate(from: history.readings + [observation])
        let next = WatchBatteryReading(id: observation.id, capturedAt: capturedAt, batteryPercent: percent,
                                       state: state, model: model, systemVersion: system,
                                       telemetry: result.telemetry, estimate: estimate, captureMode: mode)
        guard next.isValid else { return }
        reading = next
        diagnostics = result.diagnostics
        powerSourceCount = result.powerSourceCount
        refreshConnection()

        // Keep immediate state changes, manual requests and a one-minute heartbeat.
        // Foreground display can refresh every 15 seconds without writing that often.
        if let previous = history.latest, !force, next.sameBatteryState(as: previous),
           next.capturedAt.timeIntervalSince(previous.capturedAt) < 60 { return }
        guard history.record(next) else { return }
        if mode == .background { lastBackgroundSample = next.capturedAt }
        storageAvailable = await archive.save(history)
        publish(next)
    }

    private func refreshConnection() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else {
            connected = false
            companionInstalled = false
            return
        }
        companionInstalled = WCSession.default.isCompanionAppInstalled
        connected = WCSession.default.isReachable
    }

    private func publish(_ value: WatchBatteryReading) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              companionInstalled, lastSent?.id != value.id, let data = value.encoded() else { return }
        let session = WCSession.default
        let payload = [WatchBatteryReading.payloadKey: data]
        var accepted = false
        do {
            try session.updateApplicationContext(payload)
            accepted = true
        } catch {
            handoffFailed = true
        }
        if session.outstandingUserInfoTransfers.count < 8 {
            session.transferUserInfo(payload)
            accepted = true
        }
        if session.isReachable {
            session.sendMessageData(data, replyHandler: nil, errorHandler: nil)
        }
        if accepted {
            lastSent = value
            lastHandedOff = .now
            handoffFailed = false
        }
    }

    /// Send only on explicit action. A report is not embedded in history or heartbeat.
    func sendDiagnostics() async {
        guard foregroundActive, !isSampling else { return }
        await sample(force: true)
        guard let reading, let t = reading.telemetry else { return }
        let report = WatchDiagnosticReport(id: UUID(), capturedAt: reading.capturedAt,
            state: reading.state, batteryPercent: reading.batteryPercent, model: reading.model,
            systemVersion: reading.systemVersion, registryReadable: t.registryReadable,
            hidAvailable: t.hidAvailable, serviceCount: t.serviceCount, sensorCount: t.validSensorCount,
            powerSourceCount: min(powerSourceCount, 100), totalRows: diagnostics.count,
            rows: Array(diagnostics.prefix(WatchDiagnosticReport.limit)))
        pendingDiagnostics = report
        publishDiagnostics()
    }

    private func publishDiagnostics() {
        guard let report = pendingDiagnostics, let data = report.encoded(),
              WCSession.isSupported(), WCSession.default.activationState == .activated,
              companionInstalled else {
            diagnosticStatus = String(localized: "Diagnostics waiting for phone")
            return
        }
        let session = WCSession.default
        guard session.outstandingUserInfoTransfers.count < 8 else {
            diagnosticStatus = String(localized: "Diagnostics waiting for phone")
            return
        }
        let payload = [WatchDiagnosticReport.payloadKey: data]
        session.transferUserInfo(payload)
        if session.isReachable { session.sendMessage(payload, replyHandler: nil, errorHandler: nil) }
        pendingDiagnostics = nil
        diagnosticStatus = String(localized: "Diagnostics queued for phone")
    }

    private func reconnect() {
        refreshConnection()
        // A cold background launch can finish sampling before WCSession activates.
        // The observation remains in the archive and is sent when connectivity returns.
        if let latest = history.latest { publish(latest) }
        if pendingDiagnostics != nil { publishDiagnostics() }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: (any Error)?) {
        Task { @MainActor [weak self] in self?.reconnect() }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in self?.reconnect() }
    }
}
