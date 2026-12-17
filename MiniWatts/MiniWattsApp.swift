import AppIntents
import BackgroundTasks
import SwiftUI

@main
struct MiniWattsApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var monitor: PowerMonitor
    /// One per process, and alive for as long as the app is: the layer Picture in
    /// Picture draws from cannot come and go with a settings sheet.
    @State private var floatingMeter = FloatingMeterController()
    @StateObject private var watchBridge: PhoneWatchBridge

    init() {
        let monitor = PowerMonitor()
        _monitor = State(initialValue: monitor)
        let bridge = PhoneWatchBridge()
        _watchBridge = StateObject(wrappedValue: bridge)
        bridge.start()
        // The Shortcuts action runs in this process — launched in the background, with
        // no scene, when the app is not already running — and has to read through this
        // monitor's sensors rather than open its own: a process gets one working HID
        // client, and a second one reads NaN. Registered here because `init` is the
        // one place that runs on every launch, scene or no scene.
        AppDependencyManager.shared.add(dependency: monitor)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(monitor)
                .environment(floatingMeter)
                .environmentObject(watchBridge)
                .task(id: scenePhase) {
                    if scenePhase == .active {
                        await BatteryHealthDailyRefresh.runIfDue()
                        BatteryHealthDailyRefresh.schedule()
                    }
                }
        }
        .backgroundTask(.appRefresh(BatteryHealthDailyRefresh.identifier)) { _ in
            await BatteryHealthDailyRefresh.runIfDue()
            await BatteryHealthDailyRefresh.schedule()
        }
    }
}

/// A best-effort daily check of only the previously user-authorized Files folder.
/// No system log paths, new permissions, or raw-file retention.
@MainActor
enum BatteryHealthDailyRefresh {
    static let identifier = "com.hamizdev.WattTrace.analytics-refresh"
    nonisolated static let enabledKey = "batteryAnalyticsDailyEnabled"
    static let hourKey = "batteryAnalyticsDailyHour"
    static let attemptKey = "batteryAnalyticsDailyAttempt"
    static let successKey = "batteryAnalyticsDailySuccess"
    static let failedKey = "batteryAnalyticsDailyFailed"

    private static var running = false
    private static var defaults: UserDefaults { .standard }
    private static var enabled: Bool { defaults.bool(forKey: enabledKey) }
    private static var hour: Int {
        min(23, max(0, defaults.object(forKey: hourKey) == nil ? 8 : defaults.integer(forKey: hourKey)))
    }

    private static func target(for now: Date) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: now) ?? now
    }

    static func schedule() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        guard enabled else { return }
        let now = Date()
        let today = target(for: now)
        let last = Date(timeIntervalSince1970: defaults.double(forKey: attemptKey))
        let canRunToday = !Calendar.current.isDate(last, inSameDayAs: now)
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = canRunToday ? max(now, today)
            : (Calendar.current.date(byAdding: .day, value: 1, to: today) ?? now.addingTimeInterval(86_400))
        do { try BGTaskScheduler.shared.submit(request) }
        catch { defaults.set(true, forKey: failedKey) }
    }

    static func runIfDue() async {
        let now = Date()
        guard enabled, !running, now >= target(for: now),
              !Calendar.current.isDate(Date(timeIntervalSince1970: defaults.double(forKey: attemptKey)), inSameDayAs: now)
        else { return }
        running = true
        defaults.set(now.timeIntervalSince1970, forKey: attemptKey)
        defer { running = false }
        let worker = Task.detached(priority: .utility) {
            try Task.checkCancellation()
            guard UserDefaults.standard.bool(forKey: BatteryHealthDailyRefresh.enabledKey) else { throw CancellationError() }
            return try BatteryHealthFolderSource.refresh(onlyNewDays: true)
        }
        do {
            let result = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard enabled, !Task.isCancelled else { return }
            defaults.set(Date().timeIntervalSince1970, forKey: successKey)
            defaults.set(result.failed > 0, forKey: failedKey)
        } catch {
            if enabled { defaults.set(true, forKey: failedKey) }
        }
    }
}
