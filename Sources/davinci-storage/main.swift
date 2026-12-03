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
} else {
    print("Використання: davinci-storage report | check")
    exit(args.isEmpty ? 0 : 1)
}
