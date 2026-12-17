// SPDX-License-Identifier: Apache-2.0
import Foundation

nonisolated enum BatteryHealthStore {
    enum StoreError: Error, Sendable { case invalidArchive, unavailableDirectory, tooManyFiles, notRegularFile }

    static func location() throws -> URL {
        guard let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw StoreError.unavailableDirectory
        }
        return root.appendingPathComponent("WattTraceBatteryHealth", isDirectory: true)
            .appendingPathComponent("observations-v1.json")
    }

    static func load(at url: URL) throws -> BatteryHealthArchive {
        guard FileManager.default.fileExists(atPath: url.path) else { return BatteryHealthArchive() }
        let archive = try JSONDecoder().decode(BatteryHealthArchive.self, from: Data(contentsOf: url))
        guard archive.isValid else { throw StoreError.invalidArchive }
        return archive
    }

    static func save(_ archive: BatteryHealthArchive, at url: URL) throws {
        guard archive.isValid else { throw StoreError.invalidArchive }
        var directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
        // Derived local health records are not included in device backups.
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try directory.setResourceValues(resourceValues)
        #endif
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(archive)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }

    static func clear(at url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}

nonisolated struct BatteryHealthImportResult: Sendable {
    var archive: BatteryHealthArchive
    var added = 0
    var enriched = 0
    var duplicates = 0
    var conflicts = 0
    var full = 0
    var failed = 0
}

/// Called only for URLs explicitly selected with the system file importer.
/// Access is temporary and scoped to each chosen file.
nonisolated enum BatteryHealthService {
    static let maximumFiles = 20
    // A user can navigate away and reopen while an import is still running.
    // Serialize complete read/modify/write operations within this process.
    private static let archiveLock = NSLock()

    static func loadArchive(at url: URL) throws -> BatteryHealthArchive {
        archiveLock.lock()
        defer { archiveLock.unlock() }
        return try BatteryHealthStore.load(at: url)
    }

    static func clearArchive(at url: URL) throws {
        archiveLock.lock()
        defer { archiveLock.unlock() }
        try BatteryHealthStore.clear(at: url)
    }

    static func importFiles(_ urls: [URL], at storeURL: URL) throws -> BatteryHealthImportResult {
        try importBatch(urls, at: storeURL, limit: maximumFiles)
    }

    /// Store a validated record obtained from an explicit user-provided file,
    /// including one delivered through a Shortcuts file parameter.
    static func importRecord(_ record: BatteryHealthRecord, at storeURL: URL) throws -> BatteryHealthImportResult {
        guard record.isValid else { throw BatteryHealthStore.StoreError.invalidArchive }
        archiveLock.lock()
        defer { archiveLock.unlock() }
        var result = BatteryHealthImportResult(archive: try BatteryHealthStore.load(at: storeURL))
        switch result.archive.insert(record) {
        case .added: result.added = 1
        case .enriched: result.enriched = 1
        case .duplicate: result.duplicates = 1
        case .conflict: result.conflicts = 1
        case .full: result.full = 1
        }
        if result.added > 0 || result.enriched > 0 { try BatteryHealthStore.save(result.archive, at: storeURL) }
        return result
    }

    // Folder source provides a bounded list from an explicitly granted directory.
    static func importFolderFiles(_ urls: [URL], at storeURL: URL) throws -> BatteryHealthImportResult {
        try importBatch(urls, at: storeURL, limit: BatteryHealthFolderSource.maximumFiles)
    }

    private static func importBatch(_ urls: [URL], at storeURL: URL, limit: Int) throws -> BatteryHealthImportResult {
        guard urls.count <= limit else { throw BatteryHealthStore.StoreError.tooManyFiles }
        archiveLock.lock()
        defer { archiveLock.unlock() }
        var result = BatteryHealthImportResult(archive: try BatteryHealthStore.load(at: storeURL))
        for url in urls {
            try Task.checkCancellation()
            do {
                let record = try parseFile(url)
                switch result.archive.insert(record) {
                case .added: result.added += 1
                case .enriched: result.enriched += 1
                case .duplicate: result.duplicates += 1
                case .conflict: result.conflicts += 1
                case .full: result.full += 1
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                result.failed += 1
            }
        }
        // Leave the previous archive untouched if writing fails.
        if result.added > 0 || result.enriched > 0 { try BatteryHealthStore.save(result.archive, at: storeURL) }
        return result
    }

    static func parseFile(_ url: URL, filename: String? = nil) throws -> BatteryHealthRecord {
        guard url.isFileURL else { throw BatteryHealthStore.StoreError.notRegularFile }
        let sourceName = filename ?? url.lastPathComponent
        #if os(iOS) || os(macOS)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #endif
        #if os(iOS)
        // File Provider items can be remote or move during import.
        var coordinationError: NSError?
        var outcome: Result<BatteryHealthRecord, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readableURL in
            outcome = Result { try readSelectedFile(readableURL, filename: sourceName) }
        }
        if let coordinationError { throw coordinationError }
        guard let outcome else { throw BatteryHealthStore.StoreError.notRegularFile }
        return try outcome.get()
        #else
        return try readSelectedFile(url, filename: sourceName)
        #endif
    }

    private static func readSelectedFile(_ url: URL, filename: String) throws -> BatteryHealthRecord {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true else { throw BatteryHealthStore.StoreError.notRegularFile }
        if let size = info.fileSize, size > AnalyticsLogParser.maximumBytes {
            throw AnalyticsLogParser.ParseError.tooLarge
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        // Enforce the limit even when the provider's size is unknown or stale.
        while let chunk = try handle.read(upToCount: 256 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            guard data.count + chunk.count <= AnalyticsLogParser.maximumBytes else {
                throw AnalyticsLogParser.ParseError.tooLarge
            }
            data.append(chunk)
        }
        return try AnalyticsLogParser.parse(data, filename: filename)
    }
}
