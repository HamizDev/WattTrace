import SwiftUI

@main
struct WattTraceWatchApp: App {
    @StateObject private var monitor = WatchBatteryMonitor()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(monitor)
        }
        .backgroundTask(.appRefresh(WatchBatteryMonitor.refreshIdentifier)) { _ in
            await monitor.backgroundRefresh()
        }
    }
}

private struct WatchRootView: View {
    @EnvironmentObject private var monitor: WatchBatteryMonitor
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            WatchBatteryView()
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else {
                monitor.leaveForeground(scheduleRefresh: scenePhase == .background)
                return
            }
            await monitor.begin()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(15)) }
                catch { break }
                if !Task.isCancelled { await monitor.sample() }
            }
        }
    }
}

private struct WatchBatteryView: View {
    @EnvironmentObject private var monitor: WatchBatteryMonitor

    private var reading: WatchBatteryReading? { monitor.reading }
    private var telemetry: WatchHardwareTelemetry? { reading?.telemetry }

    var body: some View {
        List {
            Section {
                batterySummary
                    .listRowBackground(Color.clear)
            }

            Section("Charging") {
                metric("Battery power", readingValue(telemetry?.battery?.watts, unit: "W", decimals: 2))
                if let estimate = reading?.estimate {
                    metric("Estimated to 100%", duration(estimate.secondsRemaining))
                    metric("Recent charge rate", readingValue(estimate.percentPerHour, unit: "%/h", decimals: 1))
                    Text("Estimate from recent level changes. Charging may slow or pause.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if reading?.state == .charging {
                    Text("Collecting charging history")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                metric("Battery voltage", readingValue(telemetry?.battery?.voltage, unit: "V", decimals: 3))
                metric("Battery current", readingValue(telemetry?.battery?.current, unit: "A", decimals: 3))
                if let source = telemetry?.battery?.source {
                    sourceLabel(source)
                }
                metric("Charger input", readingValue(telemetry?.input?.watts, unit: "W", decimals: 2))
                metric("Input voltage", readingValue(telemetry?.input?.voltage, unit: "V", decimals: 3))
                metric("Input current", readingValue(telemetry?.input?.current, unit: "A", decimals: 3))
            } header: {
                Text("Electrical readings")
            } footer: {
                Text("Battery power is signed. Unavailable sensors show a dash.")
            }

            Section("Temperature") {
                metric("Battery", temperatureValue(telemetry?.batteryTemperature?.celsius))
                if let source = telemetry?.batteryTemperature?.source { sourceLabel(source) }
                metric("Chip maximum", temperatureValue(telemetry?.chipTemperature?.celsius))
                if let source = telemetry?.chipTemperature?.source { sourceLabel(source) }
                LabeledContent("Thermal pressure") {
                    Text(thermalTitle(telemetry?.thermalPressure))
                }
            }

            Section("Battery health") {
                metric("Cycle count", telemetry?.health?.cycleCount.map(String.init))
                metric("Design capacity", telemetry?.health?.designCapacity.map { "\($0) mAh" })
                metric("Maximum capacity", telemetry?.health?.maximumCapacity.map { "\($0) mAh" })
                if let source = telemetry?.health?.capacitySource {
                    Text(source == .rawMaximum ? "Raw maximum capacity" : "Nominal charge capacity")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                metric("Capacity ratio", readingValue(telemetry?.health?.capacityRatio, unit: "%", decimals: 1))
                metric("Reported health", telemetry?.health?.reportedPercent.map { "\($0)%" })
            }

            Section("History") {
                NavigationLink {
                    WatchHistoryView()
                } label: {
                    Label("Battery observations", systemImage: "clock.arrow.circlepath")
                }
                NavigationLink {
                    WatchDiagnosticsView()
                } label: {
                    Label("Sensor diagnostics", systemImage: "waveform.path")
                }
                if !monitor.storageAvailable {
                    Text("History storage unavailable")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }

            Section {
                Toggle("Background sampling", isOn: Binding(
                    get: { monitor.backgroundEnabled },
                    set: { monitor.setBackgroundEnabled($0) }
                ))
                if let date = monitor.lastBackgroundSample {
                    LabeledContent("Last background sample") {
                        Text(date, style: .relative)
                    }
                    .font(.caption)
                }
                if monitor.backgroundScheduleFailed {
                    Label("Background refresh unavailable", systemImage: "exclamationmark.circle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("Background refresh")
            } footer: {
                Text("Requests a sample about every 15 minutes. watchOS controls actual delivery.")
            }

            Section {
                Label(monitor.connected ? "Phone reachable" : "Phone not reachable",
                      systemImage: monitor.connected ? "iphone.radiowaves.left.and.right" : "iphone")
                if !monitor.companionInstalled {
                    Text("Open WattTrace on your iPhone after installing the companion.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if let date = monitor.lastHandedOff {
                    LabeledContent("Last queued for phone") {
                        Text(date, style: .time)
                    }
                    .font(.footnote)
                }
                if monitor.handoffFailed {
                    Label("Transfer unavailable. Try again.", systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                Button("Sync now", systemImage: "arrow.clockwise") {
                    Task { await monitor.sample(force: true) }
                }
                .disabled(monitor.isSampling)
                .tint(.green)
            }
        }
        .navigationTitle("WattTrace")
    }

    private var batterySummary: some View {
        VStack(spacing: 6) {
            Image(systemName: reading?.state == .charging ? "bolt.circle.fill" : "applewatch")
                .font(.title3)
                .foregroundStyle(.green)
                .accessibilityHidden(true)
            Text(verbatim: reading?.batteryPercent.map { "\($0)%" } ?? "—")
                .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(stateTitle(reading?.state))
                .font(.headline)
            if let reading {
                if let level = reading.batteryPercent {
                    ProgressView(value: Double(level), total: 100)
                        .tint(.green)
                        .accessibilityHidden(true)
                }
                Text(reading.capturedAt, style: .time)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
    }

    private func metric(_ title: LocalizedStringKey, _ value: String?) -> some View {
        LabeledContent(title) {
            Text(verbatim: value ?? "—")
                .monospacedDigit()
                .foregroundStyle(value == nil ? .secondary : .primary)
        }
    }

    private func sourceLabel(_ source: WatchHardwareSource) -> some View {
        Text(source == .registry ? "Battery registry" : (source == .iops ? "IOPS" : "HID sensor"))
            .font(.caption2)
            .foregroundStyle(.secondary)
    }

    private func duration(_ seconds: TimeInterval) -> String? {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute]
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 2
        return formatter.string(from: max(seconds, 60))
    }
}

private struct WatchHistoryView: View {
    @EnvironmentObject private var monitor: WatchBatteryMonitor

    var body: some View {
        List {
            if monitor.history.readings.isEmpty {
                Text("No observations yet")
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(monitor.history.readings.reversed())) { reading in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(reading.capturedAt, format: .dateTime.month().day().hour().minute())
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(verbatim: reading.batteryPercent.map { "\($0)%" } ?? "—")
                            .monospacedDigit()
                            .foregroundStyle(.green)
                    }
                    HStack {
                        Text(stateTitle(reading.state))
                        Spacer()
                        if let watts = reading.telemetry?.battery?.watts {
                            Text(verbatim: readingValue(watts, unit: "W", decimals: 2) ?? "—")
                                .monospacedDigit()
                        }
                    }
                    .font(.caption)
                    if reading.captureMode == .background {
                        Text("Background sample")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("History")
    }
}

private struct WatchDiagnosticsView: View {
    @EnvironmentObject private var monitor: WatchBatteryMonitor
    @State private var hideZeros = true

    private var visibleReadings: [WatchDiagnosticReading] {
        hideZeros ? monitor.diagnostics.filter { !$0.isZero } : monitor.diagnostics
    }

    var body: some View {
        List {
            Section {
                if let telemetry = monitor.reading?.telemetry {
                    LabeledContent("Battery registry") {
                        Text(telemetry.registryReadable ? "Available" : "Unavailable")
                    }
                    LabeledContent("HID sensor") {
                        Text(telemetry.hidAvailable ? "Available" : "Unavailable")
                    }
                    LabeledContent("Sensor services", value: String(telemetry.serviceCount))
                    LabeledContent("Sensor readings", value: String(telemetry.validSensorCount))
                    LabeledContent("IOPS sources", value: String(monitor.powerSourceCount))
                }
                Text("Hardware reads are experimental until validated on a physical Watch.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section {
                Button("Send diagnostics to iPhone", systemImage: "iphone.and.arrow.forward") {
                    Task { await monitor.sendDiagnostics() }
                }
                .disabled(monitor.isSampling)
                if let status = monitor.diagnosticStatus {
                    Text(verbatim: status).font(.caption2).foregroundStyle(.secondary)
                }
                Toggle("Hide zero readings", isOn: $hideZeros)
                LabeledContent("Visible readings", value: "\(visibleReadings.count)/\(monitor.diagnostics.count)")
            }
            Section("Raw readings") {
                if visibleReadings.isEmpty {
                    Text("No hardware readings")
                        .foregroundStyle(.secondary)
                }
                ForEach(visibleReadings) { item in
                    VStack(alignment: .leading) {
                        Text(verbatim: item.name).font(.caption2).foregroundStyle(.secondary)
                        Text(verbatim: item.value).font(.caption).monospacedDigit()
                    }
                }
            }
        }
        .navigationTitle("Sensors")
    }
}

private func temperatureValue(_ celsius: Double?) -> String? {
    celsius.map {
        Measurement(value: $0, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .abbreviated, usage: .weather,
                                    numberFormatStyle: .number.precision(.fractionLength(1))))
    }
}

private func readingValue(_ value: Double?, unit: String, decimals: Int) -> String? {
    guard let value else { return nil }
    return value.formatted(.number.precision(.fractionLength(decimals))) + " " + unit
}

private func stateTitle(_ state: WatchChargeState?) -> LocalizedStringResource {
    switch state {
    case .unplugged: return "On battery"
    case .charging: return "Charging"
    case .full: return "Full"
    case .unknown, nil: return "Unknown"
    }
}

private func thermalTitle(_ pressure: WatchThermalPressure?) -> LocalizedStringResource {
    switch pressure {
    case .nominal: return "Normal"
    case .fair: return "Elevated"
    case .serious: return "High"
    case .critical: return "Critical"
    case .unknown, nil: return "Unknown"
    }
}
