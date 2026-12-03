import AppKit
import SwiftUI
import StorageCore

struct SettingsView: View {
    @EnvironmentObject var model: AppModel

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = model.settings.backupFolder
        panel.prompt = "Вибрати"
        if panel.runModal() == .OK, let url = panel.url { model.settings.backupFolder = url }
    }

    /// Picks the folder of a library that is disconnected in Resolve (the one holding «Resolve Projects»).
    private func chooseLibrary(_ name: String) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Вибери папку бази «\(name)» — ту, в якій лежить «Resolve Projects»"
        panel.prompt = "Вибрати"
        guard panel.runModal() == .OK, var url = panel.url else { return }
        if url.lastPathComponent == "Resolve Projects" { url = url.deletingLastPathComponent() }
        guard FileManager.default.fileExists(atPath: url.appendingPathComponent("Resolve Projects").path) else {
            libraryError.value = "У папці «\(url.lastPathComponent)» немає «Resolve Projects» — це не база DaVinci."
            return
        }
        libraryError.value = nil
        model.settings.ignoredLibraries.remove(name)
        model.settings.extraLibraries[name] = url
    }

    @StateObject private var libraryError = Box<String?>(nil)

    private var libraryNames: [String] {
        Array(Set(model.disconnectedLibraries).union(model.settings.extraLibraries.keys)
            .union(model.settings.ignoredLibraries)).sorted()
    }

    private func projectName(_ id: String) -> String {
        model.result?.report.rows.first { $0.id == id }?.project.name ?? id
    }

    var body: some View {
        Form {
            Section("Бекап баз перед очищенням") {
                LabeledContent("Папка") {
                    HStack {
                        Text(model.settings.backupFolder.path).lineLimit(1).truncationMode(.middle)
                            .textSelection(.enabled).foregroundStyle(.secondary)
                        Button("Вибрати…", action: chooseFolder)
                        Button {
                            try? FileManager.default.createDirectory(at: model.settings.backupFolder, withIntermediateDirectories: true)
                            NSWorkspace.shared.activateFileViewerSelecting([model.settings.backupFolder])
                        } label: { Image(systemName: "arrow.right.circle") }
                        .buttonStyle(.borderless)
                        .help("Показати у Finder")
                    }
                }
                Stepper("Тримати останні \(model.settings.keepLibraryBackups)", value: $model.settings.keepLibraryBackups, in: 1...50)
                Text("Перед кожним очищенням копіюється папка «Resolve Projects» кожної бази в «дата · DaVinci Resolve версія». Найстаріші бекапи понад ліміт ідуть у Кошик.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Бекапи проєктів (Resolve Project Backups)") {
                Stepper("Лишати останні \(model.settings.keepProjectBackups) версії", value: $model.settings.keepProjectBackups, in: 1...20)
                Text("Для кожного проєкту окремо: Project.db і кожен таймлайн. Старіші вибирає «Позначити старі бекапи».")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Додаткові бази") {
                if libraryNames.isEmpty {
                    Text("Усі бази з недавніх проєктів DaVinci підключені.").foregroundStyle(.secondary)
                }
                ForEach(libraryNames, id: \.self) { name in
                    HStack {
                        if let url = model.settings.extraLibraries[name] {
                            Label(name, systemImage: "externaldrive.fill.badge.checkmark")
                            Text(url.path).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        } else if model.settings.ignoredLibraries.contains(name) {
                            Label(name, systemImage: "eye.slash").foregroundStyle(.secondary)
                            Text("ігнорується").foregroundStyle(.secondary)
                        } else {
                            Label(name, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            Text("не підключена").foregroundStyle(.secondary)
                        }
                        Spacer()
                        if model.settings.extraLibraries[name] != nil || model.settings.ignoredLibraries.contains(name) {
                            Button("Скинути") {
                                model.settings.extraLibraries[name] = nil
                                model.settings.ignoredLibraries.remove(name)
                            }.buttonStyle(.link)
                        } else {
                            Button("Вказати папку…") { chooseLibrary(name) }
                            Button("Ігнорувати") { model.settings.ignoredLibraries.insert(name) }
                        }
                    }
                }
                if let err = libraryError.value { Text(err).font(.caption).foregroundStyle(.red) }
                Text("Бази, які є в недавніх проєктах DaVinci, але відключені. Поки така база не вказана або не ігнорується, її кеш і стіли можуть виглядати як «видалені», тому автовибір вимкнено. «Вказати папку» — база лише читається, як і підключені. «Ігнорувати» — якщо базу видалено назавжди.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Не чіпати") {
                if model.settings.protectedProjectIDs.isEmpty {
                    Text("Жодного. Познач проєкт у деталях проєкту.").foregroundStyle(.secondary)
                }
                ForEach(model.settings.protectedProjectIDs.sorted(), id: \.self) { id in
                    HStack {
                        Label(projectName(id), systemImage: "lock.fill")
                        Spacer()
                        Button("Прибрати") { model.setProtected(id, false) }.buttonStyle(.link)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 620, height: 640)
    }
}
