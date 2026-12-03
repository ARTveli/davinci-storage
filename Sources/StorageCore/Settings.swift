import Foundation

/// User preferences, persisted in UserDefaults.
public struct StorageSettings: Equatable, Sendable {
    public var backupFolder: URL
    public var keepLibraryBackups: Int
    public var keepProjectBackups: Int
    public var protectedProjectIDs: Set<String>
    /// Libraries disconnected in Resolve that the user pointed at: name → library folder (scanned read-only).
    public var extraLibraries: [String: URL] = [:]
    /// Disconnected libraries the user says are gone for good (no warning for them).
    public var ignoredLibraries: Set<String> = []
    /// Resolve version (e.g. "Studio 21.2.1") the compatibility check last passed on.
    public var checkedResolveVersion: String?

    enum Key {
        static let backupFolder = "backupFolder"
        static let keepLibraryBackups = "keepLibraryBackups"
        static let keepProjectBackups = "keepProjectBackups"
        static let protectedProjectIDs = "protectedProjectIDs"
        static let extraLibraries = "extraLibraries"
        static let ignoredLibraries = "ignoredLibraries"
        static let checkedResolveVersion = "checkedResolveVersion"
    }

    public static func load(_ d: UserDefaults = .standard,
                            home: URL = FileManager.default.homeDirectoryForCurrentUser) -> StorageSettings {
        let folder = d.string(forKey: Key.backupFolder).map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? home.appendingPathComponent("DAVINCI_DATA_BASE/_BACKUPS", isDirectory: true)
        let keepLib = d.object(forKey: Key.keepLibraryBackups) as? Int ?? 10
        let keepProj = d.object(forKey: Key.keepProjectBackups) as? Int ?? 3
        let protected = Set((d.stringArray(forKey: Key.protectedProjectIDs) ?? []).map { $0.lowercased() })
        var s = StorageSettings(backupFolder: folder, keepLibraryBackups: max(1, keepLib),
                                keepProjectBackups: max(1, keepProj), protectedProjectIDs: protected)
        let extras = d.dictionary(forKey: Key.extraLibraries) as? [String: String] ?? [:]
        s.extraLibraries = extras.mapValues { URL(fileURLWithPath: $0, isDirectory: true) }
        s.ignoredLibraries = Set(d.stringArray(forKey: Key.ignoredLibraries) ?? [])
        s.checkedResolveVersion = d.string(forKey: Key.checkedResolveVersion)
        return s
    }

    public func save(_ d: UserDefaults = .standard) {
        d.set(backupFolder.path, forKey: Key.backupFolder)
        d.set(keepLibraryBackups, forKey: Key.keepLibraryBackups)
        d.set(keepProjectBackups, forKey: Key.keepProjectBackups)
        d.set(protectedProjectIDs.sorted(), forKey: Key.protectedProjectIDs)
        d.set(extraLibraries.mapValues(\.path), forKey: Key.extraLibraries)
        d.set(ignoredLibraries.sorted(), forKey: Key.ignoredLibraries)
        d.set(checkedResolveVersion, forKey: Key.checkedResolveVersion)
    }
}
