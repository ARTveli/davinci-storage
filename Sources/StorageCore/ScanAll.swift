import Foundation

public struct ScanResult: Sendable {
    public let report: Report
    public let locations: Locations
    public let projects: [Project]
    public let libraryRoots: [URL]
    /// Libraries that were reachable (these get backed up before a cleanup).
    public var libraries: [Library] = []
    /// Byte-identical LUTs, with the projects that reference each copy.
    public var luts: [LutGroup] = []
    /// Libraries Resolve knows from recent projects but that are neither connected nor added/ignored in settings.
    public var disconnectedLibraries: [String] = []
}

/// `SM_Project.ProjectVersion` values this app has been checked against (DaVinci Resolve 20–21.2.1).
public let knownProjectFormats: Set<Int> = [17]

/// Unknown formats split into older (projects from earlier DaVinci versions, not opened since) and newer/unreadable.
func formatGroups(_ unknown: Set<String>) -> (older: [String], newer: [String]) {
    let minKnown = knownProjectFormats.min() ?? 0
    var older: [String] = [], newer: [String] = []
    for v in unknown.sorted() { if let n = Int(v), n < minKnown { older.append(v) } else { newer.append(v) } }
    return (older, newer)
}

public let defaultPrefsDir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Preferences/Blackmagic Design/DaVinci Resolve", isDirectory: true)

/// Full pipeline: Resolve config → projects (read-only) → locations → scan → analyze.
public func scanAll(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                    prefsDir: URL = defaultPrefsDir,
                    extraLibraries: [String: URL] = [:],
                    ignoredLibraries: Set<String> = []) -> ScanResult {
    var warnings: [String] = []
    var config: ResolveConfig
    do {
        config = try ResolveConfigParser.load(prefsDir: prefsDir)
    } catch {
        config = ResolveConfig(libraries: [], backupRoot: nil)
        warnings.append("Не вдалося прочитати налаштування DaVinci (dblist.conf) — список баз невідомий")
    }
    if config.libraries.isEmpty && warnings.isEmpty { warnings.append("У налаштуваннях DaVinci не знайдено жодної бази на диску") }
    for name in config.skippedLibraries { warnings.append("База «\(name)» не на диску (PostgreSQL) — її проєкти не скануються") }

    // Libraries the user pointed at in settings (disconnected in Resolve) are scanned like any other, read-only.
    let connected = Set(config.libraries.map(\.name))
    let connectedRoots = Set(config.libraries.map { normalizedPath($0.root) })
    let extras = extraLibraries.sorted { $0.key < $1.key }
        .filter { !connected.contains($0.key) && !connectedRoots.contains(normalizedPath($0.value)) }
        .map { Library(name: $0.key, root: $0.value) }
    config = ResolveConfig(libraries: config.libraries + extras, backupRoot: config.backupRoot,
                           skippedLibraries: config.skippedLibraries, recentLibraries: config.recentLibraries)
    let accounted = connected.union(extraLibraries.keys).union(config.skippedLibraries).union(ignoredLibraries)
    let disconnected = config.recentLibraries.filter { !accounted.contains($0) }
    for name in disconnected {
        warnings.append("База «\(name)» є в недавніх проєктах DaVinci, але не підключена — її залишки можуть виглядати як «видалені». "
                        + "Вкажи її папку або познач «Ігнорувати» в Налаштуваннях → Додаткові бази")
    }
    if !Zstd.isAvailable { warnings.append("Бібліотека zstd недоступна — шляхи Magic Mask у проєктах можуть бути неповними") }

    var projects: [Project] = []
    var unreadable: [URL] = []
    var user = UserGalleries.empty
    for lib in config.libraries {
        guard ProjectReader.isReachable(lib) else {
            warnings.append("База «\(lib.name)» недоступна: \(lib.root.path)")
            continue
        }
        switch ProjectReader.readUserGalleries(in: lib) {
        case .success(let g):
            user.userIDs.formUnion(g.userIDs)
            user.stillIDs.formUnion(g.stillIDs)
        case .failure:
            warnings.append("Не вдалося прочитати галерею користувача (PowerGrades) у базі «\(lib.name)»")
        }
        for db in ProjectReader.findProjectDBs(in: lib) {
            switch ProjectReader.read(dbURL: db, library: lib.name) {
            case .success(let p): projects.append(p)
            case .failure: unreadable.append(db)
            }
        }
    }
    // A database format this app was not checked against: matching may be wrong, so the scan is uncertain.
    let formats = Set(projects.map { $0.formatVersion.map(String.init) ?? "невідома" })
        .subtracting(knownProjectFormats.map(String.init))
    let (older, newer) = formatGroups(formats)
    if !newer.isEmpty {
        warnings.append("Новий формат проєктів DaVinci (версія \(newer.joined(separator: ", "))) — програма ще не перевірена з ним, "
                        + "тому автовибір і «видалені» вимкнено. Запусти «Перевірка сумісності»")
    }
    if !older.isEmpty {
        let libs = Set(projects.filter { p in older.contains(p.formatVersion.map(String.init) ?? "") }.map(\.library)).sorted()
        warnings.append("Старий формат проєктів (версія \(older.joined(separator: ", "))) у базі \(libs.joined(separator: ", ")) — "
                        + "ці проєкти ще не відкривались у DaVinci 21, тож програма не перевірена з ними; автовибір і «видалені» вимкнено. "
                        + "Відкрий і збережи їх у DaVinci або відключи цю базу")
    }
    let locations = Locations.real(home: home, config: config)
    let items = scanStorage(locations, projects: projects, user: user)
    var result = ScanResult(report: analyze(projects: projects, unreadable: unreadable, items: items, warnings: warnings),
                            locations: locations, projects: projects, libraryRoots: config.libraries.map(\.root))
    result.libraries = config.libraries.filter(ProjectReader.isReachable)
    result.disconnectedLibraries = disconnected
    if let lutRoot = locations.lutRoot {
        // PowerGrades and other user galleries live in each library's User.db.
        var dbs: [(URL, String)] = projects.map { ($0.dbURL, $0.name) }
        for lib in result.libraries {
            let users = lib.root.appendingPathComponent("Resolve Projects/Users")
            for u in (try? FileManager.default.contentsOfDirectory(at: users, includingPropertiesForKeys: nil)) ?? [] {
                let db = u.appendingPathComponent("User.db")
                if FileManager.default.fileExists(atPath: db.path) { dbs.append((db, "PowerGrade · \(lib.name)")) }
            }
        }
        let usage = lutReferences(databases: dbs)
        let refs = usage.refs.merging(dctlReferences(root: lutRoot)) { $0.union($1) }
        var groups = markUsage(findLutDuplicates(root: lutRoot), refs: refs)
        // Fail closed: if any database (or zstd) could not be read, no LUT can be proven unused.
        if !usage.complete || result.report.isUncertain || !Zstd.isAvailable {
            groups = lockAll(groups, reason: "використання невідоме — не всі бази прочитано")
        }
        result.luts = groups
    }
    return result
}

public extension ScanResult {
    /// Everything the user can select: report items, old backup snapshots of unprotected projects,
    /// and LUT duplicate copies no project or DCTL uses.
    func selectableItems(keepProjectBackups: Int, protected: Set<String>) -> [StorageItem] {
        let r = report
        return r.rows.flatMap(\.items) + r.deleted.flatMap(\.items) + r.duplicates.flatMap(\.items) + r.service
            + backupTrimItems(r, keep: keepProjectBackups, protected: protected)
            + luts.flatMap(\.copies).filter(\.isSelectable).map(\.storageItem)
    }
}
