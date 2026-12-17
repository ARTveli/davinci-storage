import AppKit
import SwiftUI
import StorageCore

/// Result of «Архівувати проєкт»: what was archived, where, and what to do with the originals.
struct ArchiveSheet: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let err = model.archiveError {
                Label("Архів не створено", systemImage: "xmark.octagon.fill")
                    .font(.title2.weight(.semibold)).foregroundStyle(.red)
                Text(err).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Text("Оригінали не змінювалися. Недороблений архів видалено.").font(.callout).foregroundStyle(.secondary)
                HStack { Spacer(); Button("Закрити") { model.showingArchive = false }.keyboardShortcut(.defaultAction) }
            } else if let r = model.archiveResult {
                Label("Архів готовий і перевірений", systemImage: "checkmark.seal.fill")
                    .font(.title2.weight(.semibold)).foregroundStyle(.green)
                HStack {
                    Text(r.folder.path).font(.callout).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    Button { NSWorkspace.shared.activateFileViewerSelecting([r.notes]) } label: {
                        Image(systemName: "arrow.right.circle")
                    }
                    .buttonStyle(.borderless).help("Показати у Finder")
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(r.parts, id: \.zip) { p in
                        HStack {
                            Image(systemName: "doc.zipper").foregroundStyle(.secondary)
                            Text(p.zip.lastPathComponent)
                            Spacer()
                            Text("\(p.files) файлів · \(formatBytes(p.bytes))").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        Image(systemName: "doc.text").foregroundStyle(.secondary)
                        Text(r.notes.lastPathComponent)
                        Spacer()
                        Text("звідки кожна папка").foregroundStyle(.secondary)
                    }
                }
                Divider()
                let trashBytes = r.trashable.reduce(0) { $0 + $1.bytes }
                let shared = r.parts.flatMap(\.entries).filter { !$0.sharedWith.isEmpty }.count
                Text("Що зробити з оригіналами на диску?").font(.headline)
                Text("«У Кошик» — як звичайне очищення: спершу бекап баз, потім оригінали (\(r.trashable.count) шт., \(formatBytes(trashBytes))) у Кошик."
                     + (shared > 0 ? " Спільні з іншими проєктами (\(shared)) лишаються на місці." : ""))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Лишити на місці") { model.showingArchive = false }
                    Spacer()
                    Button("Перемістити в Кошик", role: .destructive) { model.trashArchivedOriginals() }
                        .disabled(r.trashable.isEmpty || model.resolveRunning || model.isScanning)
                        .help(model.resolveRunning ? "Закрий DaVinci, щоб очищати" : "")
                }
            }
        }
        .padding(24)
        .frame(width: 560)
    }
}
