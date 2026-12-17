import SwiftUI

struct AppleWatchBatteryCard: View {
    @EnvironmentObject private var bridge: PhoneWatchBridge

    var body: some View {
        Panel("Apple Watch", systemImage: "applewatch") {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let reading = bridge.paired && bridge.installed ? bridge.history.latest : nil
                VStack(alignment: .leading, spacing: 12) {
                    MetricGroup(spacing: 12) {
                        let percent = reading?.batteryPercent
                        Metric(caption: "Watch battery", value: percent.map(String.init) ?? String(localized: "Unknown"),
                               unit: percent == nil ? nil : "%",
                               tint: reading?.isFresh(at: context.date) == true ? .mwBattery : .mwMuted, size: 30)
                        if let reading {
                            VStack(alignment: .leading, spacing: 5) {
                                if reading.state != .unknown {
                                    Text(stateTitle(reading.state)).font(.headline)
                                }
                                Text(reading.isFresh(at: context.date) ? "Recent reading" : "Last known · stale")
                                    .font(.caption)
                                    .foregroundStyle(Color.mwMuted)
                            }
                        }
                    }
                    if let reading {
                        DetailRow(label: "Source", value: "WatchConnectivity")
                        DetailRow(label: "Watch sample time", value: reading.capturedAt.formatted(.dateTime.month().day().hour().minute().second()))
                        DetailRow(label: "Watch system", value: reading.systemVersion)
                        if let telemetry = reading.telemetry {
                            DetailRow(label: "Battery power", value: telemetry.battery?.watts.map { Formatting.watts($0) + " W" } ?? "—")
                            if let estimate = reading.estimate {
                                DetailRow(label: "Estimated to 100%", value: Formatting.duration(estimate.secondsRemaining))
                            }
                            NavigationLink {
                                WatchTelemetryDetailView(reading: reading)
                            } label: {
                                Label("Watch hardware readings", systemImage: "waveform.path")
                                    .font(.subheadline.weight(.semibold))
                            }
                        }
                    }
                    NavigationLink {
                        WatchDiagnosticReportsView()
                    } label: {
                        Label("Watch diagnostic reports", systemImage: "doc.text.magnifyingglass")
                            .font(.subheadline.weight(.semibold))
                    }
                    Text(connectionTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.mwMuted)
                    if reading != nil {
                        NavigationLink {
                            AppleWatchHistoryView()
                        } label: {
                            Label("Watch battery history", systemImage: "clock.arrow.circlepath")
                                .font(.subheadline.weight(.semibold))
                        }
                        if !bridge.storageAvailable {
                            EmptyNote(text: "Watch history is available only in memory because local storage is unavailable.")
                        }
                    } else {
                        EmptyNote(text: "Install and open WattTrace on the paired Apple Watch to send its battery observations.")
                    }
                    EmptyNote(text: "Watch data is separate from iPhone charging sessions. Updates may be delayed. Background sampling is scheduled by watchOS.")
                }
            }
        }
    }

    private var connectionTitle: LocalizedStringResource {
        if !bridge.supported { return "WatchConnectivity unavailable" }
        if bridge.activationFailed { return "Watch connection activation failed" }
        if !bridge.activated { return "Connecting to Apple Watch" }
        if !bridge.paired { return "No paired Apple Watch" }
        if !bridge.installed { return "Watch companion not installed" }
        return bridge.reachable ? "Watch reachable" : "Watch not reachable"
    }

    private func stateTitle(_ state: WatchChargeState) -> LocalizedStringResource {
        switch state {
        case .unknown: return "Unknown"
        case .unplugged: return "On battery"
        case .charging: return "Charging"
        case .full: return "Full"
        }
    }
}

private struct AppleWatchHistoryView: View {
    @EnvironmentObject private var bridge: PhoneWatchBridge

    var body: some View {
        ZStack {
            Backdrop()
            ScrollView {
                LazyVStack(spacing: 12) {
                    Panel("Watch battery history", systemImage: "clock.arrow.circlepath") {
                        VStack(alignment: .leading, spacing: 8) {
                            DetailRow(label: "Watch observations", value: String(bridge.history.readings.count))
                            EmptyNote(text: "Up to 500 received observations are kept for the active paired watch. Gaps are not filled in. Power is shown only when paired sensor readings are available.")
                        }
                    }
                    if bridge.history.readings.isEmpty {
                        Panel("No Watch observations", systemImage: "applewatch") {
                            EmptyNote(text: "Open WattTrace on the Watch to collect a reading.")
                        }
                    }
                    ForEach(Array(bridge.history.readings.reversed())) { reading in
                        Panel {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(reading.capturedAt, format: .dateTime.month().day().hour().minute().second())
                                        .font(.caption.weight(.semibold))
                                    Text(verbatim: reading.systemVersion)
                                        .font(.caption2)
                                        .foregroundStyle(Color.mwMuted)
                                    if reading.captureMode == .background {
                                        Text("Background sample").font(.caption2).foregroundStyle(Color.mwMuted)
                                    }
                                    if let watts = reading.telemetry?.battery?.watts {
                                        Text(verbatim: Formatting.watts(watts) + " W").font(.caption2)
                                    }
                                }
                                Spacer()
                                Text(stateTitle(reading.state)).font(.caption)
                                Text(verbatim: reading.batteryPercent.map { "\($0)%" } ?? "—")
                                    .font(.system(.headline, design: .monospaced))
                                    .foregroundStyle(Color.mwBattery)
                            }
                        }
                    }
                }
                .padding()
            }
        }
        .navigationTitle("Watch battery history")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func stateTitle(_ state: WatchChargeState) -> LocalizedStringResource {
        switch state {
        case .unknown: return "Unknown"
        case .unplugged: return "On battery"
        case .charging: return "Charging"
        case .full: return "Full"
        }
    }
}

private struct WatchTelemetryDetailView: View {
    let reading: WatchBatteryReading
    @AppStorage(TemperatureUnitSetting.storageKey) private var unit = TemperatureUnitSetting.automatic

    var body: some View {
        ZStack {
            Backdrop()
            ScrollView {
                LazyVStack(spacing: 12) {
                    Panel("Watch hardware readings", systemImage: "applewatch") {
                        DetailRow(label: "Watch sample time", value: reading.capturedAt.formatted(.dateTime.month().day().hour().minute().second()))
                        DetailRow(label: "Sample type", value: reading.captureMode == .background ? String(localized: "Background sample") : String(localized: "Foreground sample"))
                        EmptyNote(text: "Hardware reads are experimental until validated on a physical Watch.")
                    }
                    if let t = reading.telemetry {
                        Panel("Electrical readings", systemImage: "bolt") {
                            DetailRow(label: "Battery power", value: number(t.battery?.watts) { Formatting.watts($0) + " W" })
                            DetailRow(label: "Battery voltage", value: number(t.battery?.voltage, Formatting.volts))
                            DetailRow(label: "Battery current", value: number(t.battery?.current, Formatting.amps))
                            DetailRow(label: "Battery source", value: source(t.battery?.source))
                            DetailRow(label: "Charger input", value: number(t.input?.watts) { Formatting.watts($0) + " W" })
                            DetailRow(label: "Input voltage", value: number(t.input?.voltage, Formatting.volts))
                            DetailRow(label: "Input current", value: number(t.input?.current, Formatting.amps))
                            DetailRow(label: "Input source", value: source(t.input?.source))
                            EmptyNote(text: "Battery power is signed. Unavailable sensors show a dash.")
                        }
                        Panel("Temperature", systemImage: "thermometer") {
                            DetailRow(label: "Battery", value: number(t.batteryTemperature?.celsius) { unit.resolved.reading($0) })
                            DetailRow(label: "Battery source", value: source(t.batteryTemperature?.source))
                            DetailRow(label: "Chip maximum", value: number(t.chipTemperature?.celsius) { unit.resolved.reading($0) })
                            DetailRow(label: "Chip source", value: source(t.chipTemperature?.source))
                            DetailRow(label: "Thermal pressure", value: pressure(t.thermalPressure))
                        }
                        Panel("Battery health", systemImage: "heart") {
                            DetailRow(label: "Cycle count", value: t.health?.cycleCount.map(String.init) ?? "—")
                            DetailRow(label: "Design capacity", value: t.health?.designCapacity.map { "\($0) mAh" } ?? "—")
                            DetailRow(label: "Maximum capacity", value: t.health?.maximumCapacity.map { "\($0) mAh" } ?? "—")
                            if let capacity = t.health?.capacitySource {
                                DetailRow(label: "Source", value: capacity == .rawMaximum ? String(localized: "Raw maximum capacity") : String(localized: "Nominal charge capacity"))
                            }
                            DetailRow(label: "Capacity ratio", value: number(t.health?.capacityRatio) { Formatting.percent($0, decimals: 1) })
                            DetailRow(label: "Reported health", value: t.health?.reportedPercent.map { "\($0)%" } ?? "—")
                        }
                        Panel("Sensor diagnostics", systemImage: "waveform.path") {
                            DetailRow(label: "Battery registry", value: t.registryReadable ? String(localized: "Available") : String(localized: "Unavailable"))
                            DetailRow(label: "HID sensor", value: t.hidAvailable ? String(localized: "Available") : String(localized: "Unavailable"))
                            DetailRow(label: "Sensor services", value: String(t.serviceCount))
                            DetailRow(label: "Sensor readings", value: String(t.validSensorCount))
                        }
                    }
                    if let estimate = reading.estimate {
                        Panel("Estimated to 100%", systemImage: "clock") {
                            DetailRow(label: "Estimated to 100%", value: Formatting.duration(estimate.secondsRemaining))
                            DetailRow(label: "Recent charge rate", value: Formatting.percent(estimate.percentPerHour, decimals: 1) + "/h")
                            EmptyNote(text: "Estimate from recent level changes. Charging may slow or pause.")
                        }
                    }
                }
                .padding()
            }
        }
        .navigationTitle("Watch hardware readings")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func number(_ value: Double?, _ format: (Double) -> String) -> String {
        value.map(format) ?? "—"
    }

    private func source(_ value: WatchHardwareSource?) -> String {
        switch value {
        case .registry: String(localized: "Battery registry")
        case .hid: String(localized: "HID sensor")
        case .iops: "IOPS"
        case nil: "—"
        }
    }

    private func pressure(_ value: WatchThermalPressure) -> String {
        switch value {
        case .nominal: String(localized: "Normal")
        case .fair: String(localized: "Elevated")
        case .serious: String(localized: "High")
        case .critical: String(localized: "Critical")
        case .unknown: String(localized: "Unknown")
        }
    }
}



private struct WatchDiagnosticReportsView: View {
    @EnvironmentObject private var bridge: PhoneWatchBridge
    @State private var preview: DiagnosticReport?

    var body: some View {
        List {
            Section {
                Text("On your Watch, open Sensor diagnostics and send a report in each charging state. Reports are kept separately from battery history.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(bridge.diagnosticReports) { report in
                Section {
                    Text(report.capturedAt, format: .dateTime.month().day().hour().minute().second())
                    Text(verbatim: report.state.rawValue + " · " + (report.batteryPercent.map { "\($0)%" } ?? "—"))
                    Text(verbatim: "\(report.rows.count)/\(report.totalRows) · IOPS \(report.powerSourceCount)")
                        .foregroundStyle(.secondary)
                    DiagnosticReportActions(kind: .watch, makeText: { report.text }, present: { preview = $0 })
                }
            }
            if bridge.diagnosticReports.isEmpty {
                Text("No Watch diagnostic reports yet.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Watch diagnostic reports")
        .sheet(item: $preview) { report in DiagnosticReportPreview(report: report) }
    }
}
