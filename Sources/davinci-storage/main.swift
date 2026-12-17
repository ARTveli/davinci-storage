import Foundation
import StorageCore

let args = CommandLine.arguments.dropFirst()
/// Same libraries settings as the app (its UserDefaults domain), so the CLI sees the same picture.
let settings = StorageSettings.load(UserDefaults(suiteName: "pro.artveli.davinci-storage") ?? .standard)
func scan() -> ScanResult { scanAll(extraLibraries: settings.extraLibraries, ignoredLibraries: settings.ignoredLibraries) }

if args.first == "report" {
    let r = scan()
    print(renderReport(r.report))
    for w in r.report.warnings { print("⚠️ \(w)") }
    print("\n== Дублі LUT ==")
    for g in r.luts {
        print("\(g.copies.count) копії · зайве \(formatBytes(g.wasted))")
        for c in g.copies { print("   \(c.isSelectable ? "·" : "🔒") \(c.relativePath)\(c.usedBy.isEmpty ? "" : "  — використовується: " + c.usedBy.joined(separator: ", "))") }
    }
    print("Разом зайвого в LUT: \(formatBytes(r.luts.reduce(0) { $0 + $1.wasted }))")
} else if args.first == "check" {
    let checks = compatibilityChecks(scan(), resolveVersion: LibraryBackup.resolveVersion())
    for c in checks { print("\(c.ok ? "✓" : "✗") \(c.title): \(c.detail)") }
    exit(checks.allSatisfy(\.ok) ? 0 : 2)
} else if args.first == "archive", args.count >= 2 {
    // davinci-storage archive <назва проєкту> [папка] — те саме, що «Архівувати проєкт…» (без Кошика).
    let a = Array(args)
    let r = scan()
    let rows = r.report.rows.filter { $0.project.name == a[1] }
    guard rows.count == 1 else { print("Проєкт «\(a[1])» знайдено \(rows.count) раз(и) — потрібен рівно один"); exit(1) }
    let dest = a.count >= 3 ? URL(fileURLWithPath: a[2], isDirectory: true)
        : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    let names = Dictionary(r.report.rows.map { ($0.id, $0.project.name) }, uniquingKeysWith: { x, _ in x })
    do {
        let res = try ProjectArchive.create(row: rows[0], projectNames: names, into: dest, date: Date(),
                                            progress: { print("… \($0)") })
        for p in res.parts { print("✓ \(p.zip.lastPathComponent): \(p.files) файлів, \(formatBytes(p.bytes))") }
        print("Готово: \(res.folder.path)")
    } catch {
        print((error as? ProjectArchive.ArchiveError)?.message ?? "\(error)"); exit(1)
    }
} else if args.first == "restore", args.count >= 2 {
    // davinci-storage restore <папка архіву> — те саме, що «Відновити з архіву…».
    do {
        let plan = try ProjectRestore.plan(archive: URL(fileURLWithPath: Array(args)[1]))
        let out = try ProjectRestore.restore(plan, libraryRoots: scan().libraryRoots, progress: { print("… \($0)") })
        for o in out { print("↩︎ \(o.entry.destination.path): повернуто \(o.restored), вже були \(o.skipped)") }
    } catch {
        print((error as? ProjectRestore.RestoreError)?.message ?? "\(error)"); exit(1)
    }
} else {
    print("Використання: davinci-storage report | check | archive <проєкт> [папка] | restore <папка архіву>")
    exit(args.isEmpty ? 0 : 1)
}
