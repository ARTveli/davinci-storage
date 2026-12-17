import Foundation
import Testing
@testable import StorageCore

private func arRow(_ items: [StorageItem], id: String = "p1", name: String = "UKRAVIT") -> ProjectRow {
    let p = Project(id: id, name: name, library: "2026_new", dbURL: URL(fileURLWithPath: "/x/Project.db"),
                    lastModified: Date(), stillIDs: [], magicMaskDirs: [])
    return ProjectRow(id: id, project: p, items: items, bytes: [:], total: items.reduce(0) { $0 + $1.bytes })
}

private func arItem(_ c: StorageCore.Category, _ url: URL, ids: [String] = ["p1"]) -> StorageItem {
    StorageItem(category: c, url: url, bytes: 1, projectIDs: ids, match: .uuidFolder, label: url.lastPathComponent)
}

@Suite struct ProjectArchiveTests {
    let date = ISO8601DateFormatter().date(from: "2026-12-17T09:30:00Z")!

    @Test func onePerCategoryZipsPlusPathsFile() throws {
        let tmp = makeTempDir()
        let cacheA = tmp.appendingPathComponent("Movies/CacheClip/p1")
        let cacheB = tmp.appendingPathComponent("Library/CacheClip/p1")   // same folder name, other root
        makeFile(cacheA.appendingPathComponent("a.bin"))
        makeFile(cacheA.appendingPathComponent("sub/b.bin"))
        makeFile(cacheB.appendingPathComponent("c.bin"))
        let mask = tmp.appendingPathComponent("MAGIC_MASK/UKRAVIT/Magic Mask")
        makeFile(mask.appendingPathComponent("m1.mask"))
        let backupFile = makeFile(tmp.appendingPathComponent("Backups/UKRAVIT/Project.db.bak"))
        let downloads = tmp.appendingPathComponent("Downloads")

        let r = try ProjectArchive.create(row: arRow([arItem(.cache, cacheA), arItem(.cache, cacheB),
                                                    arItem(.magicMask, mask), arItem(.backups, backupFile)]),
                                          projectNames: [:], into: downloads, date: date,
                                          timeZone: TimeZone(identifier: "Europe/Kiev")!)

        #expect(r.folder.lastPathComponent == "UKRAVIT archive 2026-12-17 11-30")
        #expect(r.parts.map { $0.zip.lastPathComponent } == ["Cache.zip", "Magic Mask.zip", "Project Backups.zip"])
        #expect(r.parts.map(\ProjectArchive.Part.files) == [3, 1, 1])
        for p in r.parts { #expect(FileManager.default.fileExists(atPath: p.zip.path)) }

        // Both cache folders survive despite the same name.
        let listing = try ProjectArchive.zipEntries(r.parts[0].zip)
        #expect(listing.filter { !$0.hasSuffix("/") }.count == 3)

        let txt = try String(contentsOf: r.notes, encoding: .utf8)
        #expect(r.notes.lastPathComponent == "ШЛЯХИ.txt")
        #expect(txt.contains(cacheA.path) && txt.contains(cacheB.path) && txt.contains(mask.path) && txt.contains(backupFile.path))
        #expect(txt.contains("Magic Mask.zip"))
    }

    @Test func sharedItemsAreMarkedAndNotTrashable() throws {
        let tmp = makeTempDir()
        let own = tmp.appendingPathComponent("own"); makeFile(own.appendingPathComponent("a"))
        let shared = tmp.appendingPathComponent("shared"); makeFile(shared.appendingPathComponent("b"))
        let r = try ProjectArchive.create(row: arRow([arItem(.cache, own), arItem(.cache, shared, ids: ["p1", "p2"])]),
                                          projectNames: ["p2": "PODCAST_s1"], into: tmp.appendingPathComponent("D"), date: date)
        let txt = try String(contentsOf: r.notes, encoding: .utf8)
        #expect(txt.contains("спільне з: PODCAST_s1"))
        #expect(r.trashable.map(\StorageItem.url) == [own])
    }

    @Test func existingFolderGetsSuffix() throws {
        let tmp = makeTempDir()
        let own = tmp.appendingPathComponent("own"); makeFile(own.appendingPathComponent("a"))
        let d = tmp.appendingPathComponent("D")
        let a = try ProjectArchive.create(row: arRow([arItem(.cache, own)]), projectNames: [:], into: d, date: date)
        let b = try ProjectArchive.create(row: arRow([arItem(.cache, own)]), projectNames: [:], into: d, date: date)
        #expect(a.folder != b.folder)
        #expect(b.folder.lastPathComponent.hasSuffix(" (2)"))
    }

    @Test func nothingToArchiveThrows() {
        #expect(throws: ProjectArchive.ArchiveError.nothingToArchive) {
            try ProjectArchive.create(row: arRow([]), projectNames: [:], into: makeTempDir(), date: date)
        }
    }

    @Test func badZipFailsVerificationAndLeavesNoFolder() throws {
        let tmp = makeTempDir()
        let own = tmp.appendingPathComponent("own"); makeFile(own.appendingPathComponent("a")); makeFile(own.appendingPathComponent("b"))
        let d = tmp.appendingPathComponent("D")
        // A "zipper" that archives nothing: the file-count check must catch it.
        #expect(throws: ProjectArchive.ArchiveError.self) {
            try ProjectArchive.create(row: arRow([arItem(.cache, own)]), projectNames: [:], into: d, date: date,
                                      zipper: { _, zip in FileManager.default.createFile(atPath: zip.path, contents: Data()) })
        }
        #expect(((try? FileManager.default.contentsOfDirectory(atPath: d.path)) ?? []).isEmpty)
    }

    @Test func serviceAndLutItemsAreSkipped() throws {
        let tmp = makeTempDir()
        let own = tmp.appendingPathComponent("own"); makeFile(own.appendingPathComponent("a"))
        let lut = makeFile(tmp.appendingPathComponent("x.cube"), bytes: 10)
        let r = try ProjectArchive.create(row: arRow([arItem(.cache, own), arItem(.lut, lut), arItem(.service, lut)]),
                                          projectNames: [:], into: tmp.appendingPathComponent("D"), date: date)
        #expect(r.parts.map(\ProjectArchive.Part.category) == [StorageCore.Category.cache])
    }
}
