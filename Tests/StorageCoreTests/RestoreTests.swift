import Foundation
import Testing
@testable import StorageCore

private func rsItem(_ c: StorageCore.Category, _ url: URL, ids: [String] = ["p1"]) -> StorageItem {
    StorageItem(category: c, url: url, bytes: 1, projectIDs: ids, match: .uuidFolder, label: url.lastPathComponent)
}

private func rsRow(_ items: [StorageItem]) -> ProjectRow {
    let p = Project(id: "p1", name: "UKRAVIT", library: "2026_new", dbURL: URL(fileURLWithPath: "/x/Project.db"),
                    lastModified: Date(), stillIDs: [], magicMaskDirs: [])
    return ProjectRow(id: "p1", project: p, items: items, bytes: [:], total: 0)
}

private func write(_ url: URL, _ text: String) {
    try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! text.write(to: url, atomically: true, encoding: .utf8)
}

@Suite struct ProjectRestoreTests {
    /// Archives a cache folder (with a subfolder), a Magic Mask folder and a single backup file.
    private func archived() throws -> (tmp: URL, cache: URL, mask: URL, file: URL, archive: ProjectArchive.Result) {
        let tmp = makeTempDir()
        let cache = tmp.appendingPathComponent("Movies/CacheClip/p1")
        write(cache.appendingPathComponent("a.bin"), "A")
        write(cache.appendingPathComponent("sub/b.bin"), "B")
        write(cache.appendingPathComponent("sub/кадр 01.bin"), "К")
        let mask = tmp.appendingPathComponent("MAGIC MASK/UKRAVIT/Magic Mask")
        write(mask.appendingPathComponent("m1.mask"), "M")
        let file = tmp.appendingPathComponent("Backups/UKRAVIT/Project.db.bak")
        write(file, "DB")
        let r = try ProjectArchive.create(row: rsRow([rsItem(.cache, cache), rsItem(.magicMask, mask), rsItem(.backups, file)]),
                                          projectNames: [:], into: tmp.appendingPathComponent("Downloads"), date: Date())
        return (tmp, cache, mask, file, r)
    }

    @Test func planReadsPathsFile() throws {
        let a = try archived()
        let plan = try ProjectRestore.plan(archive: a.archive.folder)
        #expect(plan.map { $0.destination.path } == [a.cache.path, a.mask.path, a.file.path])
        #expect(plan.map(\ProjectRestore.Entry.zip.lastPathComponent) == ["Cache.zip", "Magic Mask.zip", "Project Backups.zip"])
        #expect(plan.map(\ProjectRestore.Entry.files) == [3, 1, 1])
        #expect(plan.allSatisfy { $0.exists })
        // The TXT itself can be chosen too.
        #expect(try ProjectRestore.plan(archive: a.archive.notes).count == 3)
    }

    @Test func restoresEverythingToOriginalPlaces() throws {
        let a = try archived()
        for u in [a.cache, a.mask.deletingLastPathComponent(), a.file] { try FileManager.default.removeItem(at: u) }
        let plan = try ProjectRestore.plan(archive: a.archive.folder)
        #expect(plan.allSatisfy { !$0.exists })
        let out = try ProjectRestore.restore(plan, libraryRoots: [])
        #expect(out.map(\ProjectRestore.Outcome.restored) == [3, 1, 1])
        #expect(try String(contentsOf: a.cache.appendingPathComponent("sub/кадр 01.bin"), encoding: .utf8) == "К")
        #expect(try String(contentsOf: a.cache.appendingPathComponent("sub/b.bin"), encoding: .utf8) == "B")
        #expect(try String(contentsOf: a.mask.appendingPathComponent("m1.mask"), encoding: .utf8) == "M")
        #expect(try String(contentsOf: a.file, encoding: .utf8) == "DB")
        // No temp leftovers next to the archive.
        let names = try FileManager.default.contentsOfDirectory(atPath: a.archive.folder.path)
        #expect(names.sorted() == ["Cache.zip", "Magic Mask.zip", "Project Backups.zip", "ШЛЯХИ.txt"])
    }

    @Test func existingFilesAreNeverOverwritten() throws {
        let a = try archived()
        try FileManager.default.removeItem(at: a.cache.appendingPathComponent("sub"))
        write(a.cache.appendingPathComponent("a.bin"), "NEWER")
        let out = try ProjectRestore.restore(try ProjectRestore.plan(archive: a.archive.folder), libraryRoots: [])
        #expect(out[0].restored == 2 && out[0].skipped == 1)
        #expect(try String(contentsOf: a.cache.appendingPathComponent("a.bin"), encoding: .utf8) == "NEWER")
        #expect(FileManager.default.fileExists(atPath: a.cache.appendingPathComponent("sub/b.bin").path))
    }

    @Test func refusesDestinationInsideLibrary() throws {
        let a = try archived()
        try FileManager.default.removeItem(at: a.cache)
        let lib = a.cache.deletingLastPathComponent()   // pretend CacheClip is a library
        #expect(throws: ProjectRestore.RestoreError.self) {
            try ProjectRestore.restore(try ProjectRestore.plan(archive: a.archive.folder), libraryRoots: [lib])
        }
        #expect(!FileManager.default.fileExists(atPath: a.cache.path))
    }

    @Test func refusesRelativeOrDotDotPaths() throws {
        let tmp = makeTempDir()
        write(tmp.appendingPathComponent("ШЛЯХИ.txt"), """
        == Cache.zip — 1 KB, файлів: 1 ==

        • x
          Звідки: /tmp/../etc/x
          Розмір: 1 KB, файлів: 1
        """)
        FileManager.default.createFile(atPath: tmp.appendingPathComponent("Cache.zip").path, contents: Data())
        #expect(throws: ProjectRestore.RestoreError.self) { try ProjectRestore.plan(archive: tmp) }
    }

    @Test func missingPathsFileThrows() {
        #expect(throws: ProjectRestore.RestoreError.self) { try ProjectRestore.plan(archive: makeTempDir()) }
    }
}
