import Foundation
import SQLite3
import Testing
@testable import StorageCore

/// Fake Resolve preferences + one disk library with one project; returns (home, prefs, libRoot).
private func fakeSetup(dblist: String? = nil, recent: String? = nil, formatVersion: Int? = 17) throws -> (URL, URL, URL) {
    let home = makeTempDir()
    let prefs = home.appendingPathComponent("Prefs")
    let lib = home.appendingPathComponent("DB")
    try FileManager.default.createDirectory(at: prefs, withIntermediateDirectories: true)
    try (dblist ?? "main:\(lib.path):*:::DISK\n").write(to: prefs.appendingPathComponent("dblist.conf"), atomically: true, encoding: .utf8)
    if let recent { try recent.write(to: prefs.appendingPathComponent("recentprojects.conf"), atomically: true, encoding: .utf8) }
    try makeProjectDB(at: lib.appendingPathComponent("Resolve Projects/Users/guest/Projects/A/Project.db"),
                      id: "11111111-1111-1111-1111-111111111111", name: "A", lastMod: 1794331426,
                      formatVersion: formatVersion)
    return (home, prefs, lib)
}

private let recentWithOld = """
disk:main:main:/A:A::bf5dcc6f-f4f9-481d-8348-be298255d81a
disk:old_2025:old_2025:3_SHORT_FILM/3K:3K:3_SHORT_FILM:bd69e4d1-e1cd-4076-a2f7-1901707b86d1
disk:old_2025:old_2025:2_AD/Archive/3KA:3KA:2_AD/Archive:bd69e4d1-e1cd-4076-a2f7-1901707b86d1

"""

// MARK: 1 — disconnected libraries

@Suite struct DisconnectedLibraryTests {
    @Test func parseRecentLibrariesUniqueInOrder() {
        #expect(ResolveConfigParser.parseRecentLibraries(recentWithOld) == ["main", "old_2025"])
        #expect(ResolveConfigParser.parseRecentLibraries("garbage\n\n") == [])
    }

    @Test func disconnectedLibraryMakesScanUncertain() throws {
        let (home, prefs, _) = try fakeSetup(recent: recentWithOld)
        let r = scanAll(home: home, prefsDir: prefs)
        #expect(r.disconnectedLibraries == ["old_2025"])
        #expect(r.report.isUncertain)
        #expect(r.report.warnings.contains { $0.contains("old_2025") })
    }

    @Test func ignoredLibraryIsNotAWarning() throws {
        let (home, prefs, _) = try fakeSetup(recent: recentWithOld)
        let r = scanAll(home: home, prefsDir: prefs, ignoredLibraries: ["old_2025"])
        #expect(r.disconnectedLibraries.isEmpty)
        #expect(!r.report.isUncertain)
    }

    @Test func missingRecentFileIsFine() throws {
        let (home, prefs, _) = try fakeSetup()
        let r = scanAll(home: home, prefsDir: prefs)
        #expect(r.disconnectedLibraries.isEmpty)
        #expect(!r.report.isUncertain)
    }

    @Test func extraLibraryIsScannedAndProtected() throws {
        let (home, prefs, _) = try fakeSetup(recent: recentWithOld)
        let old = home.appendingPathComponent("OLD")
        let oldID = "22222222-2222-2222-2222-222222222222"
        try makeProjectDB(at: old.appendingPathComponent("Resolve Projects/Users/guest/Projects/3K/Project.db"),
                          id: oldID, name: "3K", lastMod: 1700000000)
        makeFile(home.appendingPathComponent("Movies/CacheClip/\(oldID)/a.bin"))
        let r = scanAll(home: home, prefsDir: prefs, extraLibraries: ["old_2025": old])
        #expect(r.disconnectedLibraries.isEmpty)
        #expect(!r.report.isUncertain)
        // Its cache is attributed to the project, not shown as a deleted leftover.
        #expect(r.report.rows.contains { $0.project.name == "3K" && $0.project.library == "old_2025" })
        // (system-wide folders of this Mac may add their own leftovers, so only this project's cache is checked)
        #expect(!r.report.deleted.flatMap(\.items).contains { $0.projectIDs.contains(oldID) })
        // Cleaner / backup treat it like any library.
        #expect(r.libraryRoots.map(normalizedPath).contains(normalizedPath(old)))
        #expect(r.libraries.map(\.name).contains("old_2025"))
    }

    @Test func unreachableExtraLibraryWarns() throws {
        let (home, prefs, _) = try fakeSetup(recent: recentWithOld)
        let r = scanAll(home: home, prefsDir: prefs, extraLibraries: ["old_2025": home.appendingPathComponent("nope")])
        #expect(r.report.isUncertain)
        #expect(r.report.warnings.contains { $0.contains("old_2025") })
    }

    @Test func settingsRoundTripLibraries() {
        let d = UserDefaults(suiteName: "dvs-test-\(UUID().uuidString)")!
        var s = StorageSettings.load(d, home: makeTempDir())
        #expect(s.extraLibraries.isEmpty && s.ignoredLibraries.isEmpty && s.checkedResolveVersion == nil)
        s.extraLibraries = ["old_2025": URL(fileURLWithPath: "/Volumes/X/old", isDirectory: true)]
        s.ignoredLibraries = ["gone"]
        s.checkedResolveVersion = "Studio 21.2.1"
        s.save(d)
        let t = StorageSettings.load(d, home: makeTempDir())
        #expect(t.extraLibraries["old_2025"]?.path == "/Volumes/X/old")
        #expect(t.ignoredLibraries == ["gone"])
        #expect(t.checkedResolveVersion == "Studio 21.2.1")
    }
}

// MARK: 2 — compatibility

@Suite struct CompatibilityTests {
    @Test func readsFormatVersion() throws {
        let (_, _, lib) = try fakeSetup(formatVersion: 17)
        let p = try ProjectReader.read(dbURL: lib.appendingPathComponent("Resolve Projects/Users/guest/Projects/A/Project.db"),
                                       library: "main").get()
        #expect(p.formatVersion == 17)
    }

    @Test func unknownFormatVersionMakesScanUncertain() throws {
        let (home, prefs, _) = try fakeSetup(formatVersion: 18)
        let r = scanAll(home: home, prefsDir: prefs)
        #expect(r.report.isUncertain)
        #expect(r.report.warnings.contains { $0.contains("18") })
    }

    @Test func missingFormatVersionMakesScanUncertain() throws {
        let (home, prefs, _) = try fakeSetup(formatVersion: nil)
        let r = scanAll(home: home, prefsDir: prefs)
        #expect(r.report.isUncertain)
    }

    @Test func allChecksPassOnKnownSetup() throws {
        let (home, prefs, _) = try fakeSetup()
        let checks = compatibilityChecks(scanAll(home: home, prefsDir: prefs), resolveVersion: "Studio 21.2.1")
        #expect(!checks.isEmpty)
        #expect(checks.filter { !$0.ok }.isEmpty)
    }

    @Test func checksFailOnNewFormatAndDisconnected() throws {
        let (home, prefs, _) = try fakeSetup(recent: recentWithOld, formatVersion: 18)
        let checks = compatibilityChecks(scanAll(home: home, prefsDir: prefs), resolveVersion: "21.3")
        let failed = checks.filter { !$0.ok }
        #expect(failed.contains { $0.detail.contains("18") })
        #expect(failed.contains { $0.detail.contains("old_2025") })
    }
}

// MARK: 4 — Studio in the backup folder name

@Suite struct StudioVersionTests {
    private func apps(version: String) throws -> URL {
        let apps = makeTempDir()
        let contents = apps.appendingPathComponent("DaVinci Resolve/DaVinci Resolve.app/Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": version], format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        return apps
    }

    @Test func studioWhenLicenseFilePresent() throws {
        let license = makeTempDir()
        makeFile(license.appendingPathComponent(".davinciresolvestudio_14.0.lic"), bytes: 10)
        #expect(LibraryBackup.resolveVersion(appsDir: try apps(version: "21.2.1"), licenseDir: license) == "Studio 21.2.1")
        #expect(LibraryBackup.folderName(date: Date(timeIntervalSince1970: 0), version: "Studio 21.2.1",
                                         timeZone: TimeZone(identifier: "UTC")!) == "1970-01-01 00-00 · DaVinci Resolve Studio 21.2.1")
    }

    @Test func freeWhenNoLicense() throws {
        #expect(LibraryBackup.resolveVersion(appsDir: try apps(version: "21.2.1"), licenseDir: makeTempDir()) == "21.2.1")
        #expect(LibraryBackup.resolveVersion(appsDir: try apps(version: "21.2.1"),
                                             licenseDir: URL(fileURLWithPath: "/nonexistent-dvs")) == "21.2.1")
    }
}

@Suite struct FormatWordingTests {
    @Test func olderFormatIsCalledOld() throws {
        let (home, prefs, _) = try fakeSetup(formatVersion: 15)
        let r = scanAll(home: home, prefsDir: prefs)
        #expect(r.report.warnings.contains { $0.contains("Старий формат") && $0.contains("15") })
        let c = compatibilityChecks(r, resolveVersion: "21.2.2").first { $0.title == "Формат проєктів" }!
        #expect(!c.ok && c.detail.contains("старіша"))
    }

    @Test func newerFormatIsCalledNew() throws {
        let (home, prefs, _) = try fakeSetup(formatVersion: 18)
        let r = scanAll(home: home, prefsDir: prefs)
        #expect(r.report.warnings.contains { $0.contains("Новий формат") })
    }
}
