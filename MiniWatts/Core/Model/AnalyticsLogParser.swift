// SPDX-License-Identifier: Apache-2.0
import CoreFoundation
import Foundation

/// Independent, bounded parser for user-selected JSON / newline-delimited
/// Analytics logs. No private API, sandbox extension or system-file access.
nonisolated enum AnalyticsLogParser {
    static let maximumBytes = 32 * 1024 * 1024

    enum ParseError: Error, Equatable, Sendable {
        case tooLarge, noBatteryFields, missingDate, ambiguousDate
    }

    static func parse(_ data: Data, filename: String) throws -> BatteryHealthRecord {
        guard data.count <= maximumBytes else { throw ParseError.tooLarge }
        var values: [String: Double] = [:]
        var conflicts = Set<String>()
        var headerDays = Set<String>()

        func inspect(_ object: [String: Any]) {
            // Header timestamps describe the log, not when it was imported.
            if object["bug_type"] != nil, let stamp = object["timestamp"] as? String {
                let day = String(stamp.prefix(10))
                if BatteryHealthRecord.parseDay(day) != nil { headerDays.insert(day) }
            }
            let payload = (object["message"] as? [String: Any]) ?? object
            for (field, raw) in payload {
                // Known variants are mapped explicitly; no arbitrary log fields.
                let key: String
                switch field {
                case "ChemID", "last_value_ChemID": key = BatteryHealthMetric.chemID.rawValue
                case "last_value_MaximumPackTemperature": key = BatteryHealthMetric.maximumTemperature.rawValue
                case "last_value_MinimumPackTemperature": key = BatteryHealthMetric.minimumTemperature.rawValue
                default:
                    guard field.hasPrefix("last_value_") else { continue }
                    key = String(field.dropFirst("last_value_".count))
                }
                guard let number = raw as? NSNumber,
                      CFGetTypeID(number) != CFBooleanGetTypeID(),
                      BatteryHealthMetric.accepts(number.doubleValue, key: key),
                      !conflicts.contains(key) else { continue }
                let value = number.doubleValue
                if let previous = values[key], previous != value {
                    // Do not silently combine conflicting daily aggregates.
                    values.removeValue(forKey: key)
                    conflicts.insert(key)
                } else {
                    values[key] = value
                }
            }
        }

        @discardableResult
        func inspectJSON(_ bytes: Data) -> Bool {
            guard let object = try? JSONSerialization.jsonObject(with: bytes) else { return false }
            if let dictionary = object as? [String: Any] {
                inspect(dictionary)
            } else if let array = object as? [[String: Any]] {
                for dictionary in array { inspect(dictionary) }
            }
            return true
        }

        // Try complete JSON first so formatted arrays cannot lose a header
        // whose closing brace is followed by a comma. Daily .ips logs often
        // instead contain multiple independent JSON objects on separate lines.
        if !inspectJSON(data) {
            for line in data.split(separator: 0x0A) {
                inspectJSON(Data(line))
            }
        }
        guard !BatteryHealthMetric.coreKeys.isDisjoint(with: values.keys) else {
            throw ParseError.noBatteryFields
        }
        guard headerDays.count <= 1 else { throw ParseError.ambiguousDate }
        let basename = (filename as NSString).lastPathComponent
        let fileDay = basename.hasPrefix("Analytics-")
            ? String(basename.dropFirst("Analytics-".count).prefix(10)) : ""
        let validFileDay = BatteryHealthRecord.parseDay(fileDay) == nil ? nil : fileDay
        // Prefer the real metadata timestamp. A renamed file without a header
        // date is rejected rather than inventing today's date.
        guard let day = headerDays.first ?? validFileDay else { throw ParseError.missingDate }
        return BatteryHealthRecord(day: day, values: values, conflictingKeys: conflicts.sorted())
    }
}
