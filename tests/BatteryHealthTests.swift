// SPDX-License-Identifier: Apache-2.0
import Foundation

@main
struct BatteryHealthTests {
    static func main() throws {
        let data = Data("""
        {"bug_type":"211","timestamp":"2026-12-10 13:00:00.00 +0800","deviceId":"do-not-keep"}
        {"name":"BatteryConfigValueHistogram","message":{"last_value_CycleCount":0,"last_value_NominalChargeCapacity":4930,"last_value_DesignCapacity":4823,"last_value_MaximumFCC":5000,"last_value_MaximumCapacityPercent":100,"last_value_WeightedRa":45,"last_value_RaTable_1":18,"last_value_SafetyEvent0":0,"last_value_BatterySerialChanged":0,"last_value_SerialNumber":123456}}
        broken line
        {"message":{"last_value_CycleCount":0,"last_value_AppleRawMaxCapacity":4900,"last_value_DailyMaxSoc":88,"last_value_DailyMinSoc":20,"last_value_QmaxCell0":5100}}
        """.utf8)
        let record = try AnalyticsLogParser.parse(data, filename: "renamed.ips")
        precondition(record.day == "2026-12-10")
        precondition(record[.cycles] == 0 && record[.nominal] == 4930)
        precondition(record[.systemHealth] == 100 && record[.weightedRa] == 45)
        precondition(record.values["SafetyEvent0"] == 0 && record.values["SerialNumber"] == nil)
        precondition(record[.chemicalWeightedRa] == nil && record.values["SafetyEvent1"] == nil)
        precondition(abs((record.reportedPeakRatio ?? 0) - 98.6) < 0.0001)
        precondition((record.designRatio ?? 0) > 100)

        let conflict = try AnalyticsLogParser.parse(Data("""
        {"message":{"last_value_CycleCount":12,"last_value_NominalChargeCapacity":5000,"last_value_MaximumFCC":4800,"last_value_DesignCapacity":true,"last_value_RaTable_1":22}}
        {"message":{"last_value_CycleCount":13,"last_value_RaTable_1":23,"last_value_DailyMinSoc":-1}}
        """.utf8), filename: "Analytics-2026-12-11-010101.ips.ca.synced")
        precondition(conflict[.cycles] == nil && conflict[.design] == nil && conflict[.minimumSOC] == nil)
        precondition(conflict.conflictingKeys == ["CycleCount", "RaTable_1"])
        precondition(conflict.designRatio == nil && (conflict.reportedPeakRatio ?? 0) > 100)

        let pretty = try AnalyticsLogParser.parse(Data("""
        [
          {"bug_type":"211","timestamp":"2026-12-12 01:00:00 +0000"},
          {"message":{"last_value_CycleCount":7,"last_value_NominalChargeCapacity":4700}}
        ]
        """.utf8), filename: "renamed.json")
        precondition(pretty.day == "2026-12-12" && pretty[.cycles] == 7 && pretty.reportedPeakRatio == nil)

        func expectError(_ input: String, _ filename: String, _ expected: AnalyticsLogParser.ParseError) {
            do {
                _ = try AnalyticsLogParser.parse(Data(input.utf8), filename: filename)
                fatalError("Expected parse error")
            } catch let error as AnalyticsLogParser.ParseError {
                precondition(error == expected)
            } catch { fatalError("Unexpected error: \(error)") }
        }
        expectError("{\"message\":{\"last_value_CycleCount\":1}}", "renamed.ips", .missingDate)
        expectError("{\"message\":{\"last_value_CycleCount\":1}}", "Analytics-2026-02-30.ips", .missingDate)
        expectError("{\"message\":{\"last_value_CycleCount\":true}}", "Analytics-2026-12-10.ips", .noBatteryFields)
        expectError("""
        {"bug_type":"211","timestamp":"2026-12-10"}
        {"bug_type":"211","timestamp":"2026-12-11"}
        {"message":{"last_value_CycleCount":1}}
        """, "renamed.ips", .ambiguousDate)
        do {
            _ = try AnalyticsLogParser.parse(Data(count: AnalyticsLogParser.maximumBytes + 1), filename: "x")
            fatalError("Expected oversized error")
        } catch AnalyticsLogParser.ParseError.tooLarge {}

        var archive = BatteryHealthArchive()
        precondition(archive.insert(pretty) == .added)
        precondition(archive.insert(record) == .added)
        precondition(archive.insert(record) == .duplicate)
        precondition(archive.insert(conflict) == .added)
        let extra = try AnalyticsLogParser.parse(Data("""
        {"message":{"last_value_CycleCount":0,"last_value_MaximumPackVoltage":4400,"last_value_MinimumPackVoltage":3000,"last_value_MaximumChargeCurrent":5500,"last_value_MaximumDischargeCurrent":-8000,"last_value_AverageTemperature":325.5,"last_value_MaximumPackTemperature":450,"last_value_MinimumPackTemperature":-20,"last_value_TotalOperatingTime":250,"ChemID":321,"last_value_GasGaugeFirmwareVersion":17,"last_value_KioskModeHighSocDays":0,"last_value_TemperatureSamples":99,"last_value_SafetyEvent1":2,"last_value_DailyMinSoc":20,"last_value_DailyMaxSoc":88}}
        """.utf8), filename: "Analytics-2026-12-10.ips")
        precondition(extra[.maximumVoltage] == 4400 && extra[.maximumDischargeCurrent] == -8000)
        precondition(extra[.averageTemperature] == 325.5 && extra[.minimumTemperature] == -20)
        precondition(extra[.chemID] == 321 && extra[.gaugeFirmware] == 17)
        precondition(extra[.kioskHighSOCDays] == 0 && extra[.totalOperatingTime] == 250)
        precondition(extra.socRange == 20...88)
        precondition(archive.insert(extra) == .enriched)
        let enriched = archive.records.first!
        precondition(enriched.safetyCoverage == 2 && enriched.reportedSafetyTotal == 2)
        precondition(enriched[.nominal] == record[.nominal] && enriched[.maximumTemperature] == 450)
        precondition(archive.insert(extra) == .duplicate)
        let noSafety = BatteryHealthRecord(day: "2026-12-01", values: ["CycleCount": 1], conflictingKeys: [])
        precondition(noSafety.reportedSafetyTotal == nil && noSafety.safetyCoverage == 0)
        let reverse = BatteryHealthRecord(day: "2026-12-02", values: ["CycleCount": 1, "DailyMinSoc": 80, "DailyMaxSoc": 20], conflictingKeys: [])
        precondition(reverse.socRange == nil)
        let different = BatteryHealthRecord(day: record.day, values: ["CycleCount": 10], conflictingKeys: [])
        precondition(archive.insert(different) == .conflict)
        precondition(archive.records.map(\.day) == ["2026-12-10", "2026-12-11", "2026-12-12"])
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = folder.appendingPathComponent("health.json")
        let empty = try BatteryHealthStore.load(at: store)
        precondition(empty.records.isEmpty)
        try BatteryHealthStore.save(archive, at: store)
        let restored = try BatteryHealthStore.load(at: store)
        precondition(restored == archive)
        let csvData = try BatteryHealthExport.encode(archive, format: .csv)
        let csv = String(decoding: csvData, as: UTF8.self)
        let csvRows = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        precondition(csvRows.count == 4 && csvRows.allSatisfy { $0.components(separatedBy: ",").count == csvRows[0].components(separatedBy: ",").count })
        precondition(csv.contains("MaximumDischargeCurrent") && csv.contains("-8000.0") && !csv.contains("SerialNumber"))
        let exportedJSON = try BatteryHealthExport.encode(archive, format: .json)
        let decoded = try JSONDecoder().decode(BatteryHealthArchive.self, from: exportedJSON)
        precondition(decoded == archive)
        let saved = try String(contentsOf: store, encoding: .utf8)
        precondition(!saved.contains("deviceId") && !saved.contains("SerialNumber") && !saved.contains("renamed.ips"))
        let log = folder.appendingPathComponent("Analytics-2026-12-13.ips")
        try Data("{\"message\":{\"last_value_CycleCount\":8}}".utf8).write(to: log)
        let unrelated = folder.appendingPathComponent("Other-2026-12-13.ips")
        try Data().write(to: unrelated)
        let subfolder = folder.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
        try Data().write(to: subfolder.appendingPathComponent("Analytics-2026-12-12.ips"))
        let symbolic = folder.appendingPathComponent("Analytics-2026-12-11.ips")
        try FileManager.default.createSymbolicLink(at: symbolic, withDestinationURL: log)
        let candidates = try BatteryHealthFolderSource.candidates(in: folder)
        precondition(candidates.map(\.lastPathComponent) == [log.lastPathComponent])
        precondition(BatteryHealthFolderSource.isCandidate("Analytics-2026-12-13-010101.ips.ca.synced"))
        precondition(!BatteryHealthFolderSource.isCandidate("Analytics-2026-02-30.ips"))
        let result = try BatteryHealthService.importFiles([log, log, folder.appendingPathComponent("missing")], at: store)
        precondition(result.added == 1 && result.duplicates == 1 && result.failed == 1)
        precondition(result.archive.records.count == 4)
        let shortcutRecord = try AnalyticsLogParser.parse(Data("{\"last_value_CycleCount\":9}".utf8),
                                                            filename: "Analytics-2026-12-14.ips")
        let shortcutResult = try BatteryHealthService.importRecord(shortcutRecord, at: store)
        precondition(shortcutResult.added == 1 && shortcutResult.archive.records.count == 5)
        let duplicate = try BatteryHealthService.importRecord(shortcutRecord, at: store)
        precondition(duplicate.duplicates == 1)
        let invalid = BatteryHealthRecord(day: "2026-12-15", values: ["SerialNumber": 123], conflictingKeys: [])
        do {
            _ = try BatteryHealthService.importRecord(invalid, at: store)
            fatalError("Expected invalid record rejection")
        } catch BatteryHealthStore.StoreError.invalidArchive {}
        let afterInvalid = try BatteryHealthStore.load(at: store)
        precondition(afterInvalid == duplicate.archive)
        let delivered = try BatteryHealthService.parseFile(log, filename: "Analytics-2026-12-16.ips")
        precondition(delivered.day == "2026-12-16")
        try BatteryHealthStore.clear(at: store)
        let cleared = try BatteryHealthStore.load(at: store)
        precondition(cleared.records.isEmpty)
        print("Battery health parser, ratios, archive and privacy checks passed")
    }
}
