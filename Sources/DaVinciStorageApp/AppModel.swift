import AppKit
import Foundation
import StorageCore

@MainActor
final class AppModel: ObservableObject {
    static let resolveBundleID = "com.blackmagic-design.DaVinciResolve"

    @Published private(set) var result: ScanResult?
    @Published private(set) var isScanning = false
    @Published var selected: Set<URL> = []
    @Published var months = 3
    @Published private(set) var resolveRunning = false
    @Published var lastClean: CleanResult?
    /// Outcome of the library backup made before the last cleanup (folder name or error text).
    @Published var lastBackupNote: String?
    @Published var settings = StorageSettings.load() {
        didSet {
            settings.save()
            if oldValue.extraLibraries != settings.extraLibraries || oldValue.ignoredLibraries != settings.ignoredLibraries {
                rescan()
            } else if oldValue.keepProjectBackups != settings.keepProjectBackups
                        || oldValue.protectedProjectIDs != settings.protectedProjectIDs { rebuildItems() }
        }
    }
    /// Installed DaVinci version, e.g. "Studio 21.2.1" (re-read when Resolve quits — it may have been updated).
    @Published private(set) var resolveVersion = LibraryBackup.resolveVersion()
    @Published var showingCompatibility = false
    /// «Архівувати проєкт»: progress text while running, then the result (or error) shown in a sheet.
    @Published private(set) var archiving: String?
    @Published private(set) var archiveResult: ProjectArchive.Result?
    @Published private(set) var archiveError: String?
    @Published var showingArchive = false
    /// «Відновити з архіву»: the plan read from ШЛЯХИ.txt, progress, outcome.
    @Published private(set) var restorePlan: [ProjectRestore.Entry] = []
    @Published private(set) var restoreFolder: URL?
    @Published private(set) var restoring: String?
    @Published private(set) var restoreOutcomes: [ProjectRestore.Outcome]?
    @Published private(set) var restoreError: String?
    @Published var showingRestore = false
    /// Old snapshots of unprotected projects' backups (per settings.keepProjectBackups).
    @Published private(set) var trimItems: [StorageItem] = []

    // UI state (kept here instead of @State — see Box.swift).
    @Published var section: SidebarSection? = .projects
    @Published var search = ""
    @Published var focusedProject: String? {
        didSet { if focusedProject != nil && focusedProject != oldValue { inspectorShown = true } }
    }
    @Published var inspectorShown = false
    @Published var confirming = false

    private(set) var itemsByURL: [URL: StorageItem] = [:]
    private var observers: [NSObjectProtocol] = []

    init() {
        refreshResolveRunning()
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.resolveStateChanged() }
            })
        }
        rescan()
    }

    /// After a Resolve session the old scan (and anything selected from it) may be stale.
    private func resolveStateChanged() {
        let wasRunning = resolveRunning
        refreshResolveRunning()
        if wasRunning && !resolveRunning {
            selected = []
            resolveVersion = LibraryBackup.resolveVersion()
            rescan()
        }
    }

    func refreshResolveRunning() {
        resolveRunning = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == Self.resolveBundleID }
    }

    func rescan() {
        guard !isScanning else { return }
        isScanning = true
        let s = settings
        Task.detached(priority: .userInitiated) {
            let r = scanAll(extraLibraries: s.extraLibraries, ignoredLibraries: s.ignoredLibraries)
            await MainActor.run { self.apply(r) }
        }
    }

    private func apply(_ r: ScanResult) {
        result = r
        rebuildItems()
        isScanning = false
    }

    private func rebuildItems() {
        guard let r = result else { return }
        trimItems = backupTrimItems(r.report, keep: settings.keepProjectBackups, protected: settings.protectedProjectIDs)
        var map: [URL: StorageItem] = [:]
        for it in r.selectableItems(keepProjectBackups: settings.keepProjectBackups, protected: settings.protectedProjectIDs) {
            map[it.url] = it
        }
        itemsByURL = map
        selected = selected.filter { map[$0] != nil }
    }

    // MARK: protected projects

    func isProtected(_ id: String) -> Bool { settings.protectedProjectIDs.contains(id) }

    func setProtected(_ id: String, _ on: Bool) {
        if on {
            selected = deselecting(projectID: id, from: selected, items: itemsByURL)
            settings.protectedProjectIDs.insert(id)
        } else {
            settings.protectedProjectIDs.remove(id)
        }
    }

    func selectOldBackups() { selected.formUnion(trimItems.map(\.url)) }

    func trimItems(for projectID: String) -> [StorageItem] { trimItems.filter { $0.projectIDs.contains(projectID) } }

    // MARK: selection

    var selectedBytes: Int64 { selected.reduce(0) { $0 + (itemsByURL[$1]?.bytes ?? 0) } }

    func isSelected(_ items: [StorageItem]) -> Bool {
        !items.isEmpty && items.allSatisfy { selected.contains($0.url) }
    }

    func setSelected(_ items: [StorageItem], _ on: Bool) {
        for it in items { if on { selected.insert(it.url) } else { selected.remove(it.url) } }
    }

    /// Selects everything that belongs only to projects not modified for `months` months (see `oldSelection`).
    func selectOld(months: Int) {
        guard let r = result?.report else { return }
        self.months = months
        selected.formUnion(oldSelection(r, months: months, protected: settings.protectedProjectIDs))
    }

    var selectedCount: Int { selected.count }

    /// Unique on-disk total per sidebar section.
    func total(_ s: SidebarSection) -> Int64 {
        guard let r = result?.report else { return 0 }
        let items: [StorageItem]
        switch s {
        case .projects: items = r.rows.flatMap(\.items)
        case .leftovers: items = (r.deleted + r.duplicates).flatMap(\.items)
        case .service: items = r.service
        case .luts: return result?.luts.reduce(0) { $0 + $1.wasted } ?? 0
        }
        var seen = Set<URL>()
        return items.reduce(0) { seen.insert($1.url).inserted ? $0 + $1.bytes : $0 }
    }

    var isUncertain: Bool { result?.report.isUncertain ?? true }

    // MARK: project archive

    var canArchive: Bool { !resolveRunning && !isScanning && archiving == nil }

    /// Zips the project's leftovers into ~/Downloads (one ZIP per category + ШЛЯХИ.txt). Sources stay untouched.
    func archive(_ row: ProjectRow) {
        guard canArchive else { return }
        let name = row.project.name
        archiving = name
        archiveResult = nil
        archiveError = nil
        let names = Dictionary((result?.report.rows ?? []).map { ($0.id, $0.project.name) }, uniquingKeysWith: { a, _ in a })
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        Task.detached(priority: .userInitiated) {
            do {
                let r = try ProjectArchive.create(row: row, projectNames: names, into: downloads, date: Date(),
                                                  progress: { part in Task { @MainActor in self.archiving = "\(name) · \(part)" } })
                await MainActor.run { self.archiving = nil; self.archiveResult = r; self.showingArchive = true }
            } catch {
                let msg = (error as? ProjectArchive.ArchiveError)?.message ?? error.localizedDescription
                await MainActor.run { self.archiving = nil; self.archiveError = msg; self.showingArchive = true }
            }
        }
    }

    /// After archiving: originals owned only by this project go to the Trash through the normal cleanup
    /// (fresh re-scan, library backup first). Shared items stay.
    func trashArchivedOriginals() {
        guard let r = archiveResult else { return }
        showingArchive = false
        selected = Set(r.trashable.map(\.url))
        trashSelected()
    }

    // MARK: restore from archive

    /// Lets the user pick an archive folder (or its ШЛЯХИ.txt) and shows what goes where.
    func chooseArchiveToRestore() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.plainText]
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.message = "Вибери папку архіву проєкту (з ШЛЯХИ.txt) або сам ШЛЯХИ.txt"
        panel.prompt = "Вибрати"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        restoreOutcomes = nil
        restoreError = nil
        do {
            restorePlan = try ProjectRestore.plan(archive: url)
            restoreFolder = url.pathExtension.lowercased() == "txt" ? url.deletingLastPathComponent() : url
            if restorePlan.isEmpty { restoreError = "В ШЛЯХИ.txt не знайдено жодної папки для відновлення." }
        } catch {
            restorePlan = []
            restoreError = (error as? ProjectRestore.RestoreError)?.message ?? error.localizedDescription
        }
        showingRestore = true
    }

    var canRestore: Bool { !resolveRunning && !isScanning && restoring == nil && archiving == nil && !restorePlan.isEmpty }

    func runRestore() {
        guard canRestore else { return }
        let plan = restorePlan
        let libs = result?.libraryRoots ?? []
        restoring = "…"
        Task.detached(priority: .userInitiated) {
            do {
                let out = try ProjectRestore.restore(plan, libraryRoots: libs,
                                                     progress: { part in Task { @MainActor in self.restoring = part } })
                await MainActor.run { self.restoring = nil; self.restoreOutcomes = out; self.rescan() }
            } catch {
                let msg = (error as? ProjectRestore.RestoreError)?.message ?? error.localizedDescription
                await MainActor.run { self.restoring = nil; self.restoreError = msg; self.rescan() }
            }
        }
    }

    // MARK: compatibility

    /// True until «Перевірка сумісності» has passed on the installed DaVinci version.
    var needsCompatibilityCheck: Bool { settings.checkedResolveVersion != resolveVersion }

    var compatibility: [CompatibilityCheck] {
        guard let r = result else { return [] }
        return compatibilityChecks(r, resolveVersion: resolveVersion)
    }

    /// Remembers the version only when every check passed (otherwise the reminder stays).
    func finishCompatibilityCheck() {
        let checks = compatibility
        if !checks.isEmpty && checks.allSatisfy({ $0.ok }) { settings.checkedResolveVersion = resolveVersion }
        showingCompatibility = false
    }

    /// Libraries named in recent projects that are neither connected nor handled in settings.
    var disconnectedLibraries: [String] { result?.disconnectedLibraries ?? [] }

    /// Items from leftover groups whose "deleted" status could not be proven.
    var uncertainURLs: Set<URL> {
        guard let r = result?.report else { return [] }
        return Set((r.deleted + r.duplicates).filter(\.uncertain).flatMap(\.items).map(\.url))
    }

    func isOld(_ p: Project) -> Bool {
        let cutoff = Calendar.current.date(byAdding: .month, value: -months, to: Date()) ?? Date()
        return p.lastModified < cutoff
    }

    /// Names of other projects that also use this item.
    func sharedWith(_ it: StorageItem) -> [String] {
        guard it.projectIDs.count > 1, let rows = result?.report.rows else { return [] }
        return rows.filter { it.projectIDs.contains($0.id) }.map(\.project.name)
    }

    /// Re-scans, backs up every library (and rotates old backups), then trashes only selected items that still
    /// exist with the same owners as when chosen. If the backup fails, nothing is trashed.
    func trashSelected() {
        guard result != nil, !resolveRunning, !isScanning else { return }
        let chosen = selected.compactMap { itemsByURL[$0] }
        let s = settings
        selected = []
        isScanning = true
        Task.detached(priority: .userInitiated) {
            let fresh = scanAll(extraLibraries: s.extraLibraries, ignoredLibraries: s.ignoredLibraries)
            var freshItems: [URL: StorageItem] = [:]
            for it in fresh.selectableItems(keepProjectBackups: s.keepProjectBackups, protected: s.protectedProjectIDs) {
                freshItems[it.url] = it
            }
            var ok: [URL] = []
            var stale: [(url: URL, reason: String)] = []
            for it in chosen {
                if let now = freshItems[it.url], Set(now.projectIDs) == Set(it.projectIDs) { ok.append(it.url) }
                else { stale.append((it.url, "змінилося після сканування — переглянь і вибери знову")) }
            }

            var note: String
            var res = CleanResult()
            do {
                let folder = try LibraryBackup.create(libraries: fresh.libraries, in: s.backupFolder, date: Date(),
                                                      version: LibraryBackup.resolveVersion())
                let rotated = LibraryBackup.rotate(in: s.backupFolder, keep: s.keepLibraryBackups, liveLibraries: fresh.libraries)
                note = "Бекап баз: \(folder.lastPathComponent)"
                    + (rotated.isEmpty ? "" : " · старих бекапів у Кошик: \(rotated.count)")
                let (toTrash, spared) = sparingOneCopyPerGroup(ok.sorted { $0.path < $1.path }, groups: fresh.luts)
                res = fresh.makeCleaner().clean(toTrash)
                res.failed += spared.map { ($0, "лишено як останню копію LUT") }
            } catch {
                note = "Очищення скасовано — бекап баз не вдався. "
                    + ((error as? LibraryBackup.BackupError)?.message ?? error.localizedDescription)
                res.failed = ok.map { ($0, "не видалено: бекап баз не вдався") }
            }
            res.failed += stale
            let finalNote = note
            let finalRes = res
            await MainActor.run {
                self.isScanning = false
                self.lastBackupNote = finalNote
                self.lastClean = finalRes
                self.rescan()
            }
        }
    }
}

extension MatchKind {
    var explanation: String {
        switch self {
        case .uuidFolder: "за ID проєкту"
        case .dbPath: "шлях записаний у проєкті"
        case .stillID: "за ID стілу"
        case .byName: "за назвою папки — неточно"
        case .unlinked: "не прив'язано"
        }
    }
}
