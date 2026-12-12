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
        let saved = try String(contentsOf: store, encoding: .utf8)
        precondition(!saved.contains("deviceId") && !saved.contains("SerialNumber") && !saved.contains("renamed.ips"))
        let log = folder.appendingPathComponent("Analytics-2026-12-13.ips")
        try Data("{\"message\":{\"last_value_CycleCount\":8}}".utf8).write(to: log)
        let result = try BatteryHealthService.importFiles([log, log, folder.appendingPathComponent("missing")], at: store)
        precondition(result.added == 1 && result.duplicates == 1 && result.failed == 1)
        precondition(result.archive.records.count == 4)
        try BatteryHealthStore.clear(at: store)
        let cleared = try BatteryHealthStore.load(at: store)
        precondition(cleared.records.isEmpty)
        print("Battery health parser, ratios, archive and privacy checks passed")
    }
}
