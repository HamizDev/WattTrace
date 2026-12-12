import Charts
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct BatteryHealthView: View {
    @State private var archive = BatteryHealthArchive()
    @State private var selectedDay: String?
    @State private var busy = true
    @State private var showImporter = false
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
                importPanel
                if let record = selected {
                    healthPanel(record)
                    capacityPanel(record)
                    trendPanel
                    resistancePanel(record)
                    eventsPanel(record)
                    rawPanel(record)
                }
                privacyPanel
            }
        }
        .navigationTitle("Battery health")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.data, .item],
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): beginImport(urls)
            case .failure: error = "Could not open the selected files."
            }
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
            Text("This removes only WattTrace's imported battery records, not system Analytics logs or charging history.")
        }
    }

    private var importPanel: some View {
        Panel("Analytics log import", systemImage: "doc.badge.plus") {
            VStack(alignment: .leading, spacing: 12) {
                EmptyNote(text: "Open Settings → Privacy & Security → Analytics & Improvements → Analytics Data. Share an Analytics log to Files, then import it here.")
                EmptyNote(text: "Import logs from the same device only. WattTrace cannot verify device identity. Reports are historical, not live readings.")
                Button {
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
                DetailRow(label: "Cycle at last Qmax update", value: number(record[.qmaxCycle], unit: ""))
                DetailRow(label: "Daily minimum charge level", value: number(record[.minimumSOC], unit: "%"))
                DetailRow(label: "Daily maximum charge level", value: number(record[.maximumSOC], unit: "%"))
            }
        }
    }

    private var trendPanel: some View {
        Panel("Capacity history", systemImage: "chart.xyaxis.line") {
            let samples = archive.records.filter { $0[.nominal] != nil }
            if samples.count >= 2 {
                Chart {
                    ForEach(samples) { record in
                        if let date = record.date, let capacity = record[.nominal] {
                            PointMark(x: .value("Log date", date),
                                      y: .value("Capacity (mAh)", capacity))
                                .foregroundStyle(Color.mwBattery)
                        }
                    }
                }
                .environment(\.timeZone, TimeZone(secondsFromGMT: 0) ?? .current)
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) }
                .frame(height: 180)
                EmptyNote(text: "Each point is an imported daily NCC reading in mAh. Missing days are not estimated.")
            } else {
                EmptyNote(text: "Import at least two dated logs containing NCC to compare capacity over time.")
            }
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

    private func eventsPanel(_ record: BatteryHealthRecord) -> some View {
        Panel("Battery event indicators", systemImage: "checkmark.shield") {
            VStack(alignment: .leading, spacing: 10) {
                DetailRow(label: "Manufacturing week code (raw)", value: number(record[.manufactureWeek], unit: ""))
                DetailRow(label: "Battery serial-change indicator", value: number(record[.serialChanged], unit: ""))
                DetailRow(label: "Unexpected power-off count", value: number(record[.unexpectedPowerOff], unit: ""))
                let events = BatteryHealthMetric.safetyKeys.filter { record.values[$0] != nil }
                DetailRow(label: "Available safety event fields", value: events.isEmpty ? "—" : "\(events.count)/19")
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

    private var privacyPanel: some View {
        Panel("Battery log privacy", systemImage: "lock.shield") {
            VStack(alignment: .leading, spacing: 10) {
                EmptyNote(text: "Only selected numeric battery fields and their log dates are kept locally. Original logs, file paths and device identifiers are not stored or uploaded.")
                EmptyNote(text: "Up to 20 files per import, 32 MiB per file, and 730 distinct days. Conflicting records for the same day keep the existing record. Clear history to start a new device archive.")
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

    private func load() async {
        busy = true
        defer { busy = false }
        do {
            archive = try await Task.detached(priority: .userInitiated) {
                try BatteryHealthService.loadArchive(at: BatteryHealthStore.location())
            }.value
        } catch {
            self.error = "Could not read saved battery history. You can clear the battery archive and import again."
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
