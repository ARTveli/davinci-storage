import Foundation

/// One line of the «Перевірка сумісності» report.
public struct CompatibilityCheck: Identifiable, Sendable {
    public var id: String { title }
    public let title: String
    public let ok: Bool
    public let detail: String
}

/// Checks that the on-disk format still matches what this app understands. Read-only: works from a finished scan.
/// Run it after every DaVinci update; any ✗ means the scan is already in «неточно» mode (auto-select off).
public func compatibilityChecks(_ r: ScanResult, resolveVersion: String) -> [CompatibilityCheck] {
    let w = r.report.warnings
    var checks: [CompatibilityCheck] = []

    checks.append(CompatibilityCheck(title: "Версія DaVinci", ok: true, detail: "DaVinci Resolve \(resolveVersion)"))

    let configOK = !w.contains { $0.contains("dblist.conf") || $0.contains("не знайдено жодної бази") }
    let unreachable = w.filter { $0.contains("недоступна:") }
    checks.append(CompatibilityCheck(
        title: "Список баз (dblist.conf)", ok: configOK && unreachable.isEmpty,
        detail: !configOK ? "не вдалося прочитати список баз"
            : unreachable.isEmpty ? "баз на диску: \(r.libraries.count)" : unreachable.joined(separator: "; ")))

    checks.append(CompatibilityCheck(
        title: "Відключені бази", ok: r.disconnectedLibraries.isEmpty,
        detail: r.disconnectedLibraries.isEmpty ? "немає"
            : "не підключені: " + r.disconnectedLibraries.joined(separator: ", ") + " — вкажи папку або «Ігнорувати» в Налаштуваннях"))

    let unreadable = r.report.unreadable
    checks.append(CompatibilityCheck(
        title: "Читання проєктів", ok: unreadable.isEmpty,
        detail: unreadable.isEmpty ? "прочитано всі: \(r.projects.count)"
            : "не прочитано \(unreadable.count) з \(r.projects.count + unreadable.count) — структура бази могла змінитися"))

    let versions = Set(r.projects.map { $0.formatVersion.map(String.init) ?? "невідома" })
    let unknown = versions.subtracting(knownProjectFormats.map(String.init))
    checks.append(CompatibilityCheck(
        title: "Формат проєктів", ok: unknown.isEmpty,
        detail: unknown.isEmpty ? "версія " + versions.sorted().joined(separator: ", ") + " — перевірена" : formatDetail(unknown)))

    checks.append(CompatibilityCheck(
        title: "Налаштування проєктів (zstd)", ok: Zstd.isAvailable,
        detail: Zstd.isAvailable ? "розпаковуються" : "libzstd не знайдено — встанови: brew install zstd"))

    return checks
}

private func formatDetail(_ unknown: Set<String>) -> String {
    let (older, newer) = formatGroups(unknown)
    let known = knownProjectFormats.sorted().map(String.init).joined(separator: ", ")
    var parts: [String] = []
    if !newer.isEmpty { parts.append("нова версія \(newer.joined(separator: ", ")) — потрібне оновлення програми") }
    if !older.isEmpty { parts.append("старіша версія \(older.joined(separator: ", ")) — проєкти з давніших DaVinci, не відкриті в 21") }
    return parts.joined(separator: "; ") + " (перевірено: \(known))"
}
