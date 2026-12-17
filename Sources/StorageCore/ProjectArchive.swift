import Foundation

/// «Архівувати проєкт»: copies a project's leftovers (cache, Magic Mask, backups, stills, proxy) into one
/// uncompressed ZIP per category plus `ШЛЯХИ.txt` with where each part came from. Read-only on the
/// sources: nothing is moved or deleted here — trashing the originals is a separate, confirmed step.
public enum ProjectArchive {
    public enum ArchiveError: Error, Equatable {
        case nothingToArchive
        case notEnoughSpace(needed: Int64, free: Int64)
        case zipFailed(String)
        case verificationFailed(String)

        public var message: String {
            switch self {
            case .nothingToArchive: "У проєкту немає файлів для архівації."
            case .notEnoughSpace(let n, let f): "Не вистачає місця: потрібно \(formatBytes(n)), вільно \(formatBytes(f))."
            case .zipFailed(let s): "Не вдалося створити архів: \(s)"
            case .verificationFailed(let s): "Архів не збігається з оригіналом: \(s)"
            }
        }
    }

    public struct Entry: Sendable {
        public let name: String          // top-level folder inside the zip
        public let source: URL
        public let files: Int
        public let bytes: Int64
        public let sharedWith: [String]  // other projects that use the same item
    }

    public struct Part: Sendable {
        public let category: Category
        public let zip: URL
        public let entries: [Entry]
        public var files: Int { entries.reduce(0) { $0 + $1.files } }
        public var bytes: Int64 { entries.reduce(0) { $0 + $1.bytes } }
    }

    public struct Result: Sendable {
        public let folder: URL
        public let notes: URL
        public let parts: [Part]
        /// Archived items owned only by this project — the ones that may go to the Trash afterwards.
        public let trashable: [StorageItem]
    }

    /// Categories that are archived, in archive order, with their ZIP names.
    static let order: [(Category, String)] = [(.cache, "Cache"), (.magicMask, "Magic Mask"), (.backups, "Project Backups"),
                                              (.stills, "Stills"), (.proxy, "Proxy")]

    public typealias Zipper = (_ stagingDir: URL, _ zip: URL) throws -> Void

    /// `zip -0 -r` of everything in `stagingDir` (symlinks to the sources, which zip follows).
    public static let systemZipper: Zipper = { staging, zip in
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        p.arguments = ["-0", "-r", "-q", "-X", zip.path, "."]
        p.currentDirectoryURL = staging
        let err = Pipe()
        p.standardError = err
        p.standardOutput = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 {
            let text = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw ArchiveError.zipFailed("zip завершився з кодом \(p.terminationStatus) \(text)")
        }
    }

    public static func create(row: ProjectRow, projectNames: [String: String], into downloads: URL, date: Date,
                              timeZone: TimeZone = .current, zipper: Zipper = systemZipper,
                              progress: (String) -> Void = { _ in }) throws -> Result {
        let fm = FileManager.default
        var groups: [(Category, String, [StorageItem])] = []
        for (c, name) in order {
            let its = row.items.filter { $0.category == c && fm.fileExists(atPath: $0.url.path) }
            if !its.isEmpty { groups.append((c, name, its)) }
        }
        guard !groups.isEmpty else { throw ArchiveError.nothingToArchive }

        // Sizes up front: used for the free-space check and the file-count verification.
        var stats: [URL: (Int, Int64)] = [:]
        for (_, _, its) in groups { for it in its { stats[it.url] = sourceStats(it.url) } }
        let needed = stats.values.reduce(0) { $0 + $1.1 }
        try fm.createDirectory(at: downloads, withIntermediateDirectories: true)
        if let free = try? downloads.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage, free < needed + 512 * 1024 * 1024 {
            throw ArchiveError.notEnoughSpace(needed: needed, free: free)
        }

        let folder = uniqueFolder(in: downloads, base: "\(row.project.name) archive \(stamp(date, timeZone))")
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            var parts: [Part] = []
            for (c, name, its) in groups {
                progress(name)
                let staging = fm.temporaryDirectory.appendingPathComponent("dvs-archive-\(UUID().uuidString)")
                try fm.createDirectory(at: staging, withIntermediateDirectories: true)
                defer { try? fm.removeItem(at: staging) }
                var entries: [Entry] = []
                var used = Set<String>()
                for it in its {
                    var entryName = it.url.lastPathComponent
                    var n = 2
                    while !used.insert(entryName).inserted { entryName = "\(it.url.lastPathComponent) (\(n))"; n += 1 }
                    try fm.createSymbolicLink(at: staging.appendingPathComponent(entryName), withDestinationURL: it.url)
                    let (files, bytes) = stats[it.url] ?? (0, 0)
                    let others = it.projectIDs.filter { $0 != row.id }.map { projectNames[$0] ?? $0 }
                    entries.append(Entry(name: entryName, source: it.url, files: files, bytes: bytes, sharedWith: others))
                }
                let zip = folder.appendingPathComponent(name + ".zip")
                try zipper(staging, zip)
                let part = Part(category: c, zip: zip, entries: entries)
                try verify(part)
                parts.append(part)
            }
            let notes = folder.appendingPathComponent("ШЛЯХИ.txt")
            try notesText(row: row, parts: parts, date: date, timeZone: timeZone).write(to: notes, atomically: true, encoding: .utf8)
            let archived = Set(parts.flatMap(\.entries).map(\.source))
            let trashable = row.items.filter { archived.contains($0.url) && Set($0.projectIDs) == [row.id] }
            return Result(folder: folder, notes: notes, parts: parts, trashable: trashable)
        } catch {
            // Only our own, incomplete output is removed; sources are never touched.
            try? fm.removeItem(at: folder)
            throw error
        }
    }

    /// Paths of all entries in a ZIP (`unzip -Z1`).
    public static func zipEntries(_ zip: URL) throws -> [String] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = ["-Z1", zip.path]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw ArchiveError.verificationFailed("\(zip.lastPathComponent) не читається") }
        // Lossy decoding: unzip's listing mangles some non-ASCII (Cyrillic) bytes, which made the whole
        // listing unreadable and every Cyrillic file name a failed verification. Only lines are counted.
        return String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init)
    }

    /// Every source file must be in the ZIP, and the ZIP's data must pass `unzip -t` (CRC of every file).
    static func verify(_ part: Part) throws {
        let name = part.zip.lastPathComponent
        let files = (try? zipEntries(part.zip))?.filter { !$0.hasSuffix("/") }.count ?? -1
        guard files == part.files else {
            throw ArchiveError.verificationFailed("\(name): файлів \(max(files, 0)) замість \(part.files)")
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = ["-tqq", part.zip.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw ArchiveError.verificationFailed("\(name): помилка контрольної суми") }
    }

    static func notesText(row: ProjectRow, parts: [Part], date: Date, timeZone: TimeZone) -> String {
        var s = "Архів проєкту DaVinci Resolve «\(row.project.name)» (база \(row.project.library))\n"
        s += "Створено: \(stamp(date, timeZone)) · DaVinci Storage\n"
        s += "Щоб повернути файли, розпакуй архів і поклади кожну папку за шляхом «Звідки».\n"
        for part in parts {
            s += "\n== \(part.zip.lastPathComponent) — \(formatBytes(part.bytes)), файлів: \(part.files) ==\n"
            for e in part.entries {
                s += "\n• \(e.name)\n  Звідки: \(e.source.path)\n  Розмір: \(formatBytes(e.bytes)), файлів: \(e.files)\n"
                if !e.sharedWith.isEmpty { s += "  Увага: спільне з: \(e.sharedWith.joined(separator: ", ")) — оригінал лишено на місці\n" }
            }
        }
        return s
    }

    /// File count and size of a folder (recursively) or of a single file.
    static func sourceStats(_ url: URL) -> (Int, Int64) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return (0, 0) }
        if !isDir.boolValue {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return (1, Int64(size))
        }
        return LibraryBackup.fileStats(url)
    }

    static func stamp(_ date: Date, _ tz: TimeZone) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = "yyyy-MM-dd HH-mm"
        return f.string(from: date)
    }

    static func uniqueFolder(in dir: URL, base: String) -> URL {
        var url = dir.appendingPathComponent(base, isDirectory: true)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(base) (\(n))", isDirectory: true)
            n += 1
        }
        return url
    }
}
