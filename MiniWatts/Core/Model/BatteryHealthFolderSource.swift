// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Opt-in Files folder access, using Apple's document picker and security-scoped
/// bookmark. This never seeks a system directory or follows symlinks.
nonisolated enum BatteryHealthFolderSource {
    static let maximumFiles = 45
    static let maximumEntries = 4096

    enum SourceError: Error, Sendable {
        case notDirectory, permissionDenied, staleBookmark, directoryTooLarge, noBookmark
    }

    static func isCandidate(_ name: String) -> Bool {
        guard name.hasPrefix("Analytics-") else { return false }
        let suffix = name.dropFirst("Analytics-".count)
        guard BatteryHealthRecord.parseDay(String(suffix.prefix(10))) != nil else { return false }
        let lower = name.lowercased()
        return lower.hasSuffix(".ips") || lower.hasSuffix(".synced") || lower.hasSuffix(".json")
    }

    /// Nonrecursive, newest filenames first; only regular Analytics files.
    static func candidates(in directory: URL) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
        let root = try directory.resourceValues(forKeys: keys)
        guard root.isDirectory == true, root.isSymbolicLink != true else { throw SourceError.notDirectory }
        guard let items = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: Array(keys),
                options: [.skipsSubdirectoryDescendants, .skipsHiddenFiles]) else { throw SourceError.permissionDenied }
        var count = 0
        var urls: [URL] = []
        for case let url as URL in items {
            count += 1
            guard count <= maximumEntries else { throw SourceError.directoryTooLarge }
            guard isCandidate(url.lastPathComponent) else { continue }
            let info = try url.resourceValues(forKeys: keys)
            guard info.isRegularFile == true, info.isSymbolicLink != true else { continue }
            urls.append(url)
        }
        return Array(urls.sorted { $0.lastPathComponent > $1.lastPathComponent }.prefix(maximumFiles))
    }

    #if os(iOS)
    private static let bookmarkLock = NSLock()

    private static func bookmarkLocation() throws -> URL {
        try BatteryHealthStore.location().deletingLastPathComponent()
            .appendingPathComponent("selected-folder.bookmark")
    }

    static func hasBookmark() -> Bool {
        bookmarkLock.lock()
        defer { bookmarkLock.unlock() }
        guard let url = try? bookmarkLocation() else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    static func connect(_ directory: URL) throws {
        bookmarkLock.lock()
        defer { bookmarkLock.unlock() }
        guard directory.startAccessingSecurityScopedResource() else { throw SourceError.permissionDenied }
        defer { directory.stopAccessingSecurityScopedResource() }
        let info = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isDirectory == true, info.isSymbolicLink != true else { throw SourceError.notDirectory }
        let bookmark = try directory.bookmarkData(options: .minimalBookmark,
                                                  includingResourceValuesForKeys: nil, relativeTo: nil)
        let url = try bookmarkLocation()
        var parent = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        var metadata = URLResourceValues()
        metadata.isExcludedFromBackup = true
        try parent.setResourceValues(metadata)
        try bookmark.write(to: url, options: [.atomic, .completeFileProtection])
    }

    static func disconnect() throws {
        bookmarkLock.lock()
        defer { bookmarkLock.unlock() }
        let url = try bookmarkLocation()
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    static func refresh(onlyNewDays: Bool = false) throws -> BatteryHealthImportResult {
        bookmarkLock.lock()
        defer { bookmarkLock.unlock() }
        let bookmark = try bookmarkLocation()
        guard FileManager.default.fileExists(atPath: bookmark.path) else { throw SourceError.noBookmark }
        var stale = false
        let directory = try URL(resolvingBookmarkData: Data(contentsOf: bookmark),
                                options: .withoutUI, relativeTo: nil, bookmarkDataIsStale: &stale)
        guard !stale else { throw SourceError.staleBookmark }
        guard directory.startAccessingSecurityScopedResource() else { throw SourceError.permissionDenied }
        defer { directory.stopAccessingSecurityScopedResource() }
        var coordinationError: NSError?
        var outcome: Result<[URL], Error>?
        NSFileCoordinator().coordinate(readingItemAt: directory, options: [], error: &coordinationError) { url in
            outcome = Result { try candidates(in: url) }
        }
        if let coordinationError { throw coordinationError }
        guard let outcome else { throw SourceError.permissionDenied }
        var urls = try outcome.get()
        if onlyNewDays {
            let archive = try BatteryHealthService.loadArchive(at: BatteryHealthStore.location())
            let known = Set(archive.records.map(\.day))
            urls = Array(urls.filter { url in
                let day = String(url.lastPathComponent.dropFirst("Analytics-".count).prefix(10))
                return !known.contains(day)
            }.prefix(3))
        }
        try Task.checkCancellation()
        // Directory grant remains active for the whole import; individual
        // reads are coordinated separately, without holding a directory coordinator.
        return try BatteryHealthService.importFolderFiles(urls, at: BatteryHealthStore.location())
    }
    #endif
}
