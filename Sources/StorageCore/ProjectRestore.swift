import Foundation

/// «Відновити з архіву»: puts every folder of a «Архівувати проєкт» archive back where `ШЛЯХИ.txt` says it
/// came from. Never overwrites: files already at the destination are kept, only missing ones are added.
public enum ProjectRestore {
    public enum RestoreError: Error, Equatable {
        case noPathsFile
        case badPath(String)
        case missingZip(String)
        case insideLibrary(String)
        case unzipFailed(String)

        public var message: String {
            switch self {
            case .noPathsFile: "У вибраній папці немає ШЛЯХИ.txt — це не архів DaVinci Storage."
            case .badPath(let p): "Неприпустимий шлях в ШЛЯХИ.txt: \(p)"
            case .missingZip(let z): "Немає файлу архіву \(z)."
            case .insideLibrary(let p): "Шлях усередині бази проєктів DaVinci — не відновлюю: \(p)"
            case .unzipFailed(let z): "Не вдалося розпакувати \(z)."
            }
        }
    }

    public struct Entry: Sendable {
        public let zip: URL
        public let name: String         // top-level folder (or file) inside the zip
        public let destination: URL
        public let files: Int
        public var exists: Bool { FileManager.default.fileExists(atPath: destination.path) }
    }

    public struct Outcome: Sendable {
        public let entry: Entry
        public let restored: Int
        public let skipped: Int         // already at the destination, kept as is
    }

    /// Reads `ШЛЯХИ.txt` of an archive folder (or the TXT itself).
    public static func plan(archive: URL) throws -> [Entry] {
        let folder = archive.pathExtension.lowercased() == "txt" ? archive.deletingLastPathComponent() : archive
        let txt = folder.appendingPathComponent("ШЛЯХИ.txt")
        guard let text = try? String(contentsOf: txt, encoding: .utf8) else { throw RestoreError.noPathsFile }

        var entries: [Entry] = []
        var zip: URL?
        var name: String?
        var dest: URL?
        func flush(files: Int) throws {
            guard let zip, let name, let dest else { return }
            entries.append(Entry(zip: zip, name: name, destination: dest, files: files))
        }
        for raw in text.split(whereSeparator: \.isNewline).map(String.init) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("== "), let end = line.range(of: ".zip") {
                let file = String(line[line.index(line.startIndex, offsetBy: 3)..<end.upperBound])
                let url = folder.appendingPathComponent(file)
                guard FileManager.default.fileExists(atPath: url.path) else { throw RestoreError.missingZip(file) }
                zip = url; name = nil; dest = nil
            } else if line.hasPrefix("• ") {
                name = String(line.dropFirst(2)); dest = nil
            } else if line.hasPrefix("Звідки: ") {
                let path = String(line.dropFirst("Звідки: ".count))
                guard path.hasPrefix("/"), !path.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }),
                      let n = name, !n.contains("/"), n != "..", n != "." else { throw RestoreError.badPath(path) }
                dest = URL(fileURLWithPath: path)
            } else if line.hasPrefix("Розмір: "), dest != nil {
                let files = Int(line.components(separatedBy: "файлів: ").last?.trimmingCharacters(in: .whitespaces) ?? "") ?? 0
                try flush(files: files)
                name = nil; dest = nil
            }
        }
        return entries
    }

    /// Restores every entry. All destinations are checked first; nothing is written if any is refused.
    public static func restore(_ plan: [Entry], libraryRoots: [URL], progress: (String) -> Void = { _ in }) throws -> [Outcome] {
        let libs = libraryRoots.map(normalizedPath)
        for e in plan {
            let d = normalizedPath(e.destination)
            if libs.contains(where: { d == $0 || d.hasPrefix($0 + "/") || $0.hasPrefix(d + "/") }) {
                throw RestoreError.insideLibrary(e.destination.path)
            }
        }
        let fm = FileManager.default
        var outcomes: [Outcome] = []
        for zip in orderedUnique(plan.map(\.zip)) {
            progress(zip.deletingPathExtension().lastPathComponent)
            // Extract next to the archive (same disk as Downloads), then move files into place.
            let temp = zip.deletingLastPathComponent().appendingPathComponent(".restore-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: temp, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: temp) }
            try unzip(zip, to: temp)
            for e in plan where e.zip == zip {
                let src = temp.appendingPathComponent(e.name)
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: src.path, isDirectory: &isDir) else {
                    outcomes.append(Outcome(entry: e, restored: 0, skipped: 0)); continue
                }
                var restored = 0, skipped = 0
                if isDir.boolValue {
                    let walker = fm.enumerator(at: src, includingPropertiesForKeys: [.isRegularFileKey])
                    var files: [URL] = []
                    while let f = walker?.nextObject() as? URL {
                        if (try? f.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { files.append(f) }
                    }
                    for f in files {
                        let rel = String(f.standardizedFileURL.path.dropFirst(src.standardizedFileURL.path.count + 1))
                        let target = e.destination.appendingPathComponent(rel)
                        if fm.fileExists(atPath: target.path) { skipped += 1; continue }
                        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try fm.moveItem(at: f, to: target)
                        restored += 1
                    }
                } else if fm.fileExists(atPath: e.destination.path) {
                    skipped = 1
                } else {
                    try fm.createDirectory(at: e.destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try fm.moveItem(at: src, to: e.destination)
                    restored = 1
                }
                outcomes.append(Outcome(entry: e, restored: restored, skipped: skipped))
            }
        }
        return outcomes
    }

    /// `ditto -x -k` keeps UTF-8 (Cyrillic) file names intact.
    static func unzip(_ zip: URL, to dir: URL) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", zip.path, dir.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw RestoreError.unzipFailed(zip.lastPathComponent) }
    }

    private static func orderedUnique(_ urls: [URL]) -> [URL] {
        var seen = Set<URL>()
        return urls.filter { seen.insert($0).inserted }
    }
}
