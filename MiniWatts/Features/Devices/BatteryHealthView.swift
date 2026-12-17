// SPDX-License-Identifier: Apache-2.0
import Charts
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct BatteryHealthView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var archive = BatteryHealthArchive()
    @State private var selectedDay: String?
    @State private var busy = true
    @State private var showImporter = false
    @State private var selectingFolder = false
    @State private var folderConnected = false
    @AppStorage(BatteryHealthDailyRefresh.enabledKey) private var dailyEnabled = false
    @AppStorage(BatteryHealthDailyRefresh.hourKey) private var dailyHour = 8
    @AppStorage(BatteryHealthDailyRefresh.attemptKey) private var dailyAttempt = 0.0
    @AppStorage(BatteryHealthDailyRefresh.successKey) private var dailySuccess = 0.0
    @AppStorage(BatteryHealthDailyRefresh.failedKey) private var dailyFailed = false
    @State private var exportFormat: BatteryHealthExport.Format = .csv
    @State private var exportDocument: BatteryHealthExportFile?
    @State private var showExporter = false
    @State private var didExport = false
    @State private var showClear = false
    @State private var error: LocalizedStringResource?
    @State private var importResult: BatteryHealthImportResult?
    @State private var copied = false

    private var selected: BatteryHealthRecord? {
        archive.records.first { $0.day == selectedDay } ?? archive.records.last
    }

    var body: some View {
        ZStack {
            Backdrop()
            PanelScroll {
                BatteryHealthLiveSummary()
                importPanel
                folderPanel
                if let record = selected {
                    healthPanel(record)
                    capacityPanel(record)
                    trendPanel
                    resistancePanel(record)
                    lifetimePanel(record)
                    eventsPanel(record)
                    rawPanel(record)
                    exportPanel
                }
                privacyPanel
            }
        }
        .navigationTitle("Battery health")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, !busy { reloadSavedHistory() }
        }
        .onChange(of: dailySuccess) { _, _ in
            if !busy { reloadSavedHistory() }
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: selectingFolder ? [.folder] : [.data, .item],
                      allowsMultipleSelection: !selectingFolder) { result in
            switch result {
            case .success(let urls):
                if selectingFolder {
                    if let url = urls.first { connectFolder(url) }
                } else { beginImport(urls) }
            case .failure: error = "Could not open the selected files."
            }
        }
        .fileExporter(isPresented: $showExporter, document: exportDocument,
                      contentType: exportFormat == .json ? .json : .commaSeparatedText,
                      defaultFilename: "WattTrace-battery-health") { result in
            switch result {
            case .success: didExport = true
            case .failure: error = "Could not export battery history."
            }
            exportDocument = nil
        }
        .alert("Battery health", isPresented: Binding(
            get: { error != nil },
            set: { if !$0 { error = nil } }
        )) {
            Button("OK", role: .cancel) { error = nil }
        } message: {
            if let error { Text(error) }
        }
        .confirmationDialog("Clear imported battery history?", isPresented: $showClear,
                            titleVisibility: .visible) {
            Button("Clear battery history", role: .destructive) { clear() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes only WattTrace's imported battery records. Disconnect the folder too if you do not want its logs imported again.")
        }
    }

    private var importPanel: some View {
        Panel("Analytics log import", systemImage: "doc.badge.plus") {
            VStack(alignment: .leading, spacing: 12) {
                EmptyNote(text: "Open Settings → Privacy & Security → Analytics & Improvements → Analytics Data. Share an Analytics log to Files, then import it here.")
                EmptyNote(text: "Import logs from the same device only. WattTrace cannot verify device identity. Reports are historical, not live readings.")
                Button {
                    selectingFolder = false
                    showImporter = true
                } label: {
                    HStack {
                        if busy { ProgressView() } else { Image(systemName: "square.and.arrow.down") }
                        Text("Import Analytics logs").fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                }
                .primaryActionStyle()
                .disabled(busy)
                Button("Reload saved battery history", systemImage: "arrow.clockwise") {
                    reloadSavedHistory()
                }
                .buttonStyle(.bordered)
                .disabled(busy)
                NavigationLink {
                    BatteryAnalyticsImportGuide()
                } label: {
                    Label("Import from the share sheet", systemImage: "square.and.arrow.up")
                        .font(.subheadline)
                }
                DetailRow(label: "Imported days", value: String(archive.records.count))
                if !archive.records.isEmpty {
                    Picker("Log date", selection: $selectedDay) {
                        Text("Latest log").tag(nil as String?)
                        ForEach(archive.records.reversed()) { record in
                            Text(verbatim: record.day).tag(Optional(record.day))
                        }
                    }
                    .pickerStyle(.menu)
                    .disabled(busy)
                } else if !busy {
                    EmptyNote(text: "No battery reports yet. Enable Share iPhone Analytics if necessary and wait for a daily log to be generated.")
                }
                if let result = importResult {
                    VStack(spacing: 0) {
                        DetailRow(label: "New days", value: String(result.added))
                        DetailRow(label: "Days enriched with more fields", value: String(result.enriched))
                        DetailRow(label: "Duplicate days skipped", value: String(result.duplicates))
                        DetailRow(label: "Conflicting days skipped", value: String(result.conflicts))
                        DetailRow(label: "Archive limit reached", value: String(result.full))
                        DetailRow(label: "Files not imported", value: String(result.failed))
                    }
                    if result.failed > 0 {
                        EmptyNote(text: "Some files were unreadable, too large, undated, or did not contain supported battery fields.")
                    }
                }
            }
        }
    }

    private var folderPanel: some View {
        Panel("Log folder", systemImage: "folder") {
            VStack(alignment: .leading, spacing: 12) {
                EmptyNote(text: "Choose a folder in Files where you save Analytics logs. WattTrace can refresh that folder on opening this page, but cannot automatically access protected system logs.")
                Label(folderConnected ? "Log folder connected" : "No log folder connected",
                      systemImage: folderConnected ? "checkmark.circle" : "folder.badge.questionmark")
                    .font(.subheadline)
                Button("Choose log folder", systemImage: "folder.badge.plus") {
                    selectingFolder = true
                    showImporter = true
                }
                .buttonStyle(.bordered)
                .disabled(busy)
                if folderConnected {
                    Toggle("Daily automatic refresh", isOn: $dailyEnabled)
                        .disabled(busy)
                        .onChange(of: dailyEnabled) { _, _ in BatteryHealthDailyRefresh.schedule() }
                    if dailyEnabled {
                        Picker("Preferred refresh time", selection: $dailyHour) {
                            ForEach(0..<24) { hour in
                                Text(verbatim: String(format: "%02d:00", hour)).tag(hour)
                            }
                        }
                        .onChange(of: dailyHour) { _, _ in BatteryHealthDailyRefresh.schedule() }
                        EmptyNote(text: "iOS schedules the refresh at or after this time. A missed check can run on the next app launch. Only new days in your selected Files folder are checked.")
                        if dailySuccess > 0 {
                            DetailRow(label: "Last automatic refresh", value: Date(timeIntervalSince1970: dailySuccess).formatted(.dateTime.month().day().hour().minute()))
                        }
                        if dailyFailed {
                            EmptyNote(text: "Automatic refresh could not finish. Refresh the selected folder manually if needed.")
                        } else if dailyAttempt > 0 && dailySuccess == 0 {
                            EmptyNote(text: "Automatic refresh has not completed yet.")
                        }
                    }
                    Button("Refresh log folder", systemImage: "arrow.clockwise") { refreshFolder() }
                        .buttonStyle(.bordered)
                        .disabled(busy)
                    Button("Disconnect log folder", role: .destructive) { disconnectFolder() }
                        .disabled(busy)
                    EmptyNote(text: "Refresh reads up to the newest 45 matching files in the selected folder only. Access can be revoked in iOS settings or by disconnecting here.")
                }
            }
        }
    }

    private func healthPanel(_ record: BatteryHealthRecord) -> some View {
        Panel("Battery overview", systemImage: "battery.100") {
            VStack(alignment: .leading, spacing: 12) {
                DetailRow(label: "Log date", value: record.day)
                MetricGroup {
                    Metric(caption: "Reported battery health", value: number(record[.systemHealth], unit: "%"),
                           tint: .primary, size: 28)
                    Metric(caption: "Cycle count", value: number(record[.cycles], unit: ""),
                           tint: .primary, size: 28)
                }
                DetailRow(label: "Current full-charge capacity (NCC)", value: number(record[.nominal], unit: "mAh"))
                DetailRow(label: "Capacity relative to reported peak", value: number(record.reportedPeakRatio, unit: "%", decimals: 1))
                DetailRow(label: "Capacity relative to design", value: number(record.designRatio, unit: "%", decimals: 1))
                DetailRow(label: "Raw capacity relative to design", value: number(record.rawDesignRatio, unit: "%", decimals: 1))
                DetailRow(label: "NCC minus design capacity", value: number(record.designDelta, unit: "mAh"))
                EmptyNote(text: "Ratios use reported capacities only, are not capped at 100%, and are not independent measurements of chemical health.")
                if !record.conflictingKeys.isEmpty {
                    EmptyNote(text: "Conflicting values in the log were omitted rather than combined.")
                }
            }
        }
    }

    private func capacityPanel(_ record: BatteryHealthRecord) -> some View {
        Panel("Battery capacity details", systemImage: "battery.75percent") {
            VStack(spacing: 0) {
                DetailRow(label: "Design capacity", value: number(record[.design], unit: "mAh"))
                DetailRow(label: "Raw maximum capacity", value: number(record[.rawMax], unit: "mAh"))
                DetailRow(label: "Reported maximum FCC", value: number(record[.maximumFCC], unit: "mAh"))
                DetailRow(label: "Reported minimum FCC", value: number(record[.minimumFCC], unit: "mAh"))
                DetailRow(label: "Qmax (cell 0)", value: number(record[.qmax], unit: "mAh"))
                DetailRow(label: "Maximum NCC", value: number(record[.nccMax], unit: "mAh"))
                DetailRow(label: "Minimum NCC", value: number(record[.nccMin], unit: "mAh"))
                DetailRow(label: "Maximum Qmax", value: number(record[.maximumQmax], unit: "mAh"))
                DetailRow(label: "Minimum Qmax", value: number(record[.minimumQmax], unit: "mAh"))
                DetailRow(label: "Cycle at last Qmax update", value: number(record[.qmaxCycle], unit: ""))
                DetailRow(label: "Daily minimum charge level", value: number(record[.minimumSOC], unit: "%"))
                DetailRow(label: "Daily maximum charge level", value: number(record[.maximumSOC], unit: "%"))
            }
        }
    }

    private var trendPanel: some View {
        Panel("Battery history trends", systemImage: "chart.xyaxis.line") {
            VStack(alignment: .leading, spacing: 16) {
                trendChart("Full-charge capacity (NCC)", metric: .nominal, axis: "Capacity (mAh)", color: .mwBattery)
                trendChart("Raw maximum capacity", metric: .rawMax, axis: "Capacity (mAh)", color: .mwWireless)
                trendChart("Reported battery health", metric: .systemHealth, axis: "Health (%)", color: .mwAccent)
                trendChart("Cycle count", metric: .cycles, axis: "Cycle count", color: .mwWireless)
                Text("Daily charge-level range").font(.subheadline.weight(.semibold))
                let ranges = archive.records.filter { $0.socRange != nil }
                if !ranges.isEmpty {
                    Chart {
                        ForEach(ranges) { record in
                            if let date = record.date, let range = record.socRange {
                                BarMark(x: .value("Log date", date, unit: .day),
                                        yStart: .value("Daily minimum charge level", range.lowerBound),
                                        yEnd: .value("Daily maximum charge level", range.upperBound))
                                    .foregroundStyle(Color.mwBattery)
                            }
                        }
                    }
                    .environment(\.timeZone, TimeZone(secondsFromGMT: 0) ?? .current)
                    .chartYScale(domain: 0...100)
                    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) }
                    .frame(height: 155)
                    EmptyNote(text: "Each bar is the reported daily minimum and maximum charge level. Reversed or missing bounds are omitted.")
                } else {
                    EmptyNote(text: "No valid daily charge-level ranges in the imported logs.")
                }
                EmptyNote(text: "Each point is a dated log observation, not a continuous or live reading. Missing days are not estimated.")
            }
        }
    }

    @ViewBuilder
    private func trendChart(_ title: LocalizedStringResource, metric: BatteryHealthMetric,
                            axis: String, color: Color) -> some View {
        Text(title).font(.subheadline.weight(.semibold))
        let samples = archive.records.filter { $0[metric] != nil }
        if samples.count >= 2 {
            Chart {
                ForEach(samples) { record in
                    if let date = record.date, let value = record[metric] {
                        PointMark(x: .value("Log date", date), y: .value(axis, value))
                            .foregroundStyle(color)
                    }
                }
            }
            .environment(\.timeZone, TimeZone(secondsFromGMT: 0) ?? .current)
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) }
            .frame(height: 155)
        } else {
            EmptyNote(text: "At least two dated readings are needed for this trend.")
        }
    }

    private func resistancePanel(_ record: BatteryHealthRecord) -> some View {
        Panel("Cell resistance", systemImage: "waveform.path") {
            VStack(alignment: .leading, spacing: 10) {
                DetailRow(label: "Weighted Ra (raw)", value: number(record[.weightedRa], unit: ""))
                DetailRow(label: "Chemical weighted Ra (raw)", value: number(record[.chemicalWeightedRa], unit: ""))
                let indices = (1...15).filter { record.values["RaTable_\($0)"] != nil }
                if !indices.isEmpty {
                    Chart(indices, id: \.self) { index in
                        if let value = record.values["RaTable_\(index)"] {
                            BarMark(x: .value("Ra index", index), y: .value("Raw Ra", value))
                                .foregroundStyle(Color.mwWireless)
                        }
                    }
                    .frame(height: 160)
                }
                EmptyNote(text: "Ra values are shown in reported log units. Scaling and interpretation can vary by gauge; no universal health threshold is applied.")
            }
        }
    }

    private func lifetimePanel(_ record: BatteryHealthRecord) -> some View {
        Panel("Battery lifetime telemetry", systemImage: "gauge.with.dots.needle.67percent") {
            VStack(alignment: .leading, spacing: 10) {
                VStack(spacing: 0) {
                    DetailRow(label: "Maximum pack voltage (reported mV)", value: number(record[.maximumVoltage], unit: "mV"))
                    DetailRow(label: "Minimum pack voltage (reported mV)", value: number(record[.minimumVoltage], unit: "mV"))
                    DetailRow(label: "Maximum charge current (reported mA)", value: number(record[.maximumChargeCurrent], unit: "mA"))
                    DetailRow(label: "Maximum discharge current (reported mA)", value: number(record[.maximumDischargeCurrent], unit: "mA"))
                    DetailRow(label: "Average temperature (raw)", value: number(record[.averageTemperature], unit: "", decimals: 2))
                    DetailRow(label: "Maximum temperature (raw)", value: number(record[.maximumTemperature], unit: "", decimals: 2))
                    DetailRow(label: "Minimum temperature (raw)", value: number(record[.minimumTemperature], unit: "", decimals: 2))
                    DetailRow(label: "Temperature sample count", value: number(record[.temperatureSamples], unit: ""))
                    DetailRow(label: "Total operating time (raw)", value: number(record[.totalOperatingTime], unit: ""))
                    DetailRow(label: "ChemID", value: number(record[.chemID], unit: ""))
                    DetailRow(label: "Gas gauge firmware code", value: number(record[.gaugeFirmware], unit: ""))
                    DetailRow(label: "Kiosk high-SOC days", value: number(record[.kioskHighSOCDays], unit: ""))
                }
                EmptyNote(text: "These are historical gauge aggregates, not real-time values. Temperature and operating-time units remain raw until verified; independently reported voltage and current maxima are not an observed peak wattage.")
            }
        }
    }

    private func eventsPanel(_ record: BatteryHealthRecord) -> some View {
        Panel("Battery event indicators", systemImage: "checkmark.shield") {
            VStack(alignment: .leading, spacing: 10) {
                DetailRow(label: "Manufacturing week code (raw)", value: number(record[.manufactureWeek], unit: ""))
                DetailRow(label: "Battery serial-change indicator", value: number(record[.serialChanged], unit: ""))
                DetailRow(label: "Unexpected power-off count", value: number(record[.unexpectedPowerOff], unit: ""))
                DetailRow(label: "Available safety event fields", value: "\(record.safetyCoverage)/19")
                DetailRow(label: "Sum of available safety counters", value: number(record.reportedSafetyTotal, unit: ""))
                if record.safetyCoverage < 19 {
                    EmptyNote(text: "Safety counter coverage is incomplete. Missing counters are not zero.")
                }
                DisclosureGroup("Safety event details") {
                    ForEach(BatteryHealthMetric.safetyKeys, id: \.self) { key in
                        HStack {
                            Text(verbatim: key).font(.caption)
                            Spacer()
                            Text(verbatim: number(record.values[key], unit: "")).monospacedDigit()
                        }
                    }
                }
                EmptyNote(text: "These are log indicators, not proof of battery authenticity, replacement, safety or device condition.")
            }
        }
    }

    private func rawPanel(_ record: BatteryHealthRecord) -> some View {
        Panel("Raw battery telemetry", systemImage: "list.bullet.rectangle") {
            VStack(alignment: .leading, spacing: 10) {
                DisclosureGroup("Selected battery fields") {
                    ForEach(record.values.keys.sorted(), id: \.self) { key in
                        HStack(alignment: .firstTextBaseline) {
                            Text(verbatim: key)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 8)
                            Text(verbatim: number(record.values[key], unit: "", decimals: 2))
                                .font(.caption.monospacedDigit())
                        }
                        Divider()
                    }
                }
                Button("Copy battery fields", systemImage: "doc.on.doc") {
                    let lines = record.values.keys.sorted().map { key in
                        "\(key): \(record.values[key].map { String($0) } ?? "—")"
                    }
                    UIPasteboard.general.string = ([record.day] + lines).joined(separator: "\n")
                    copied = true
                }
                if copied {
                    Text("Battery fields copied").font(.caption).foregroundStyle(Color.mwBattery)
                }
            }
        }
        .onChange(of: record.day) { _, _ in copied = false }
    }

    private var exportPanel: some View {
        Panel("Export battery history", systemImage: "square.and.arrow.up") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("File format", selection: $exportFormat) {
                    Text("CSV").tag(BatteryHealthExport.Format.csv)
                    Text("JSON").tag(BatteryHealthExport.Format.json)
                }
                .pickerStyle(.segmented)
                .disabled(busy || showExporter)
                Button("Export to Files", systemImage: "square.and.arrow.up") { prepareExport() }
                    .primaryActionStyle()
                    .disabled(busy || archive.records.isEmpty)
                EmptyNote(text: "Exports contain selected battery readings and log dates only. Review the report before sharing.")
                if didExport { Label("File saved", systemImage: "checkmark.circle").font(.caption) }
            }
        }
    }

    private var privacyPanel: some View {
        Panel("Battery log privacy", systemImage: "lock.shield") {
            VStack(alignment: .leading, spacing: 10) {
                EmptyNote(text: "Only selected numeric battery fields and dates are archived. An optional Files bookmark is stored separately for folder refresh. Original logs and device identifiers are not uploaded.")
                EmptyNote(text: "Up to 20 selected files or 45 folder files per refresh, 32 MiB per file, and 730 distinct days. Nonconflicting new fields can enrich a saved day; conflicting readings preserve existing data.")
                EmptyNote(text: "Disconnect the log folder and clear history before importing logs from another device.")
                Button("Clear battery history", role: .destructive) { showClear = true }
                    .disabled(busy)
            }
        }
    }

    private func number(_ value: Double?, unit: String, decimals: Int = 0) -> String {
        guard let value else { return "—" }
        let text = value.formatted(.number.precision(.fractionLength(0...decimals)))
        return unit.isEmpty ? text : "\(text) \(unit)"
    }

    private func reloadSavedHistory() {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                archive = try await Task.detached(priority: .userInitiated) {
                    try BatteryHealthService.loadArchive(at: BatteryHealthStore.location())
                }.value
            } catch {
                self.error = "Could not read saved battery history. You can clear the battery archive and import again."
            }
        }
    }

    private func load() async {
        busy = true
        defer { busy = false }
        do {
            archive = try await Task.detached(priority: .userInitiated) {
                try BatteryHealthService.loadArchive(at: BatteryHealthStore.location())
            }.value
        } catch {
            self.error = "Could not read saved battery history. You can clear the battery archive and import again."
            return
        }
        folderConnected = await Task.detached { BatteryHealthFolderSource.hasBookmark() }.value
        if folderConnected && !Task.isCancelled && !dailyEnabled {
            await performFolderRefresh()
        }
    }

    private func connectFolder(_ url: URL) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await Task.detached(priority: .userInitiated) { try BatteryHealthFolderSource.connect(url) }.value
                folderConnected = true
                await performFolderRefresh()
            } catch {
                self.error = "Could not connect the log folder. Choose it again or import files manually."
            }
        }
    }

    private func refreshFolder() {
        guard !busy, folderConnected else { return }
        busy = true
        Task {
            defer { busy = false }
            await performFolderRefresh()
        }
    }

    private func performFolderRefresh() async {
        importResult = nil
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try BatteryHealthFolderSource.refresh()
            }.value
            archive = result.archive
            importResult = result
            selectedDay = nil
            copied = false
        } catch {
            self.error = "Could not refresh the log folder. Choose it again or import files manually."
        }
    }

    private func disconnectFolder() {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await Task.detached { try BatteryHealthFolderSource.disconnect() }.value
                folderConnected = false
                dailyEnabled = false
                BatteryHealthDailyRefresh.schedule()
            } catch {
                self.error = "Could not disconnect the log folder."
            }
        }
    }

    private func prepareExport() {
        guard !busy, !archive.records.isEmpty else { return }
        busy = true
        didExport = false
        let snapshot = archive
        let format = exportFormat
        Task {
            defer { busy = false }
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    try BatteryHealthExport.encode(snapshot, format: format)
                }.value
                exportDocument = BatteryHealthExportFile(data: data)
                showExporter = true
            } catch {
                self.error = "Could not export battery history."
            }
        }
    }

    private func beginImport(_ urls: [URL]) {
        guard !busy, !urls.isEmpty else { return }
        guard urls.count <= BatteryHealthService.maximumFiles else {
            error = "Select no more than 20 Analytics files at once."
            return
        }
        busy = true
        importResult = nil
        Task {
            defer { busy = false }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try BatteryHealthService.importFiles(urls, at: BatteryHealthStore.location())
                }.value
                archive = result.archive
                importResult = result
                selectedDay = nil
                copied = false
            } catch {
                self.error = "Could not save imported battery history. Existing records were not replaced."
            }
        }
    }

    private func clear() {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try BatteryHealthService.clearArchive(at: BatteryHealthStore.location())
                }.value
                archive = BatteryHealthArchive()
                selectedDay = nil
                importResult = nil
                copied = false
            } catch {
                self.error = "Could not clear battery history."
            }
        }
    }
}


private nonisolated struct BatteryHealthExportFile: FileDocument, Sendable {
    static var readableContentTypes: [UTType] { [.commaSeparatedText, .json] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}


/// Keep the live snapshot dependency out of the historical chart hierarchy.
private struct BatteryHealthLiveSummary: View {
    @Environment(PowerMonitor.self) private var monitor

    var body: some View {
        let snapshot = monitor.snapshot
        let cycles = snapshot.cycleCount.flatMap { $0 >= 0 ? $0 : nil }
        let design = snapshot.designCapacity.flatMap { $0 > 0 ? $0 : nil }
        let maximum = snapshot.maxCapacity.flatMap { $0 > 0 ? $0 : nil }
        let ratio = maximum.flatMap { value in design.map { Double(value) / Double($0) * 100 } }
        Panel("Current registry readings", systemImage: "battery.100") {
            VStack(alignment: .leading, spacing: 10) {
                DetailRow(label: "Cycle count", value: cycles.map(String.init))
                DetailRow(label: "Design capacity", value: design.map { "\($0) mAh" })
                DetailRow(label: "Registry maximum capacity", value: maximum.map { "\($0) mAh" })
                DetailRow(label: "Registry capacity relative to design", value: ratio.map {
                    $0.formatted(.number.precision(.fractionLength(1))) + " %"
                })
                DetailRow(label: "Sample time", value: Formatting.clock(snapshot.date))
                EmptyNote(text: "These optional IOPMPowerSource readings use the existing live snapshot, not the imported log. The capacity ratio is not Apple's reported health percentage. A dash means the registry did not supply a usable value.")
                #if targetEnvironment(simulator)
                EmptyNote(text: "Simulator data is not evidence of hardware sensor compatibility.",
                          systemImage: "exclamationmark.triangle")
                #endif
            }
        }
    }
}

private struct BatteryAnalyticsImportGuide: View {
    var body: some View {
        Form {
            Section("One-time Shortcuts setup") {
                Text("Create a shortcut in Apple's Shortcuts app and enable Show in Share Sheet in its details.")
                Text("Set the shortcut to receive Files. Add WattTrace's Import Battery Analytics action and pass Shortcut Input to its Analytics log parameter.")
                Text("Optionally add Show Result after the import action to display the import status.")
            }
            Section("Import a daily report") {
                Text("Open an Analytics log in Settings → Privacy & Security → Analytics & Improvements → Analytics Data. Tap Share and choose your shortcut.")
                Text("Return to WattTrace → Devices → Battery health. Tap Reload saved battery history if the report is not shown yet.")
            }
            Section("Import limits") {
                Text("The shortcut receives only the file you explicitly share. It does not read protected system logs. If iOS does not offer the shortcut or passes unsupported input, save the file to Files and use the normal importer.")
            }
        }
        .navigationTitle("Import from the share sheet")
        .navigationBarTitleDisplayMode(.inline)
    }
}
