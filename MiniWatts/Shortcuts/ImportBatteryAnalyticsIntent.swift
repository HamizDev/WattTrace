// SPDX-License-Identifier: Apache-2.0
import AppIntents
import Foundation

/// Shortcuts can receive a file from the system share sheet and pass it here.
/// There is no system-directory access, persistent access grant, or raw log
/// copy. Only the explicit input file is read and validated.
struct ImportBatteryAnalyticsIntent: AppIntent {
    nonisolated static var title: LocalizedStringResource { "Import Battery Analytics" }

    nonisolated static var description: IntentDescription? {
        IntentDescription("Imports an Analytics file you explicitly share into WattTrace's local battery history. Use only logs from your own selected device.")
    }

    @Parameter(title: "Analytics log")
    var log: IntentFile

    nonisolated static var parameterSummary: some ParameterSummary {
        Summary("Import \(\.$log) into battery history")
    }

    nonisolated func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let file = log
        let filename = file.filename
        do {
            let record: BatteryHealthRecord
            if let url = file.fileURL {
                // A provider may give the temporary file a different filename.
                // Keep the original provided name as the date fallback.
                record = try BatteryHealthService.parseFile(url, filename: filename)
            } else {
                // The system already supplied the bytes in memory.
                record = try AnalyticsLogParser.parse(file.data, filename: filename)
            }
            try Task.checkCancellation()
            let result = try BatteryHealthService.importRecord(record, at: BatteryHealthStore.location())
            let message: String
            if result.added > 0 {
                message = String(localized: "Battery log imported: \(record.day)")
            } else if result.enriched > 0 {
                message = String(localized: "Battery log updated: \(record.day)")
            } else if result.duplicates > 0 {
                message = String(localized: "Battery log already imported: \(record.day)")
            } else if result.conflicts > 0 {
                message = String(localized: "Conflicting battery log skipped: \(record.day)")
            } else {
                message = String(localized: "Battery history is full. Clear it before importing more dates.")
            }
            return .result(value: message)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw BatteryAnalyticsIntentError.importFailed
        }
    }
}

private nonisolated enum BatteryAnalyticsIntentError: LocalizedError {
    case importFailed

    var errorDescription: String? {
        String(localized: "Could not import the battery log. Select a dated Analytics file under 32 MiB and make sure local history is readable.")
    }
}
