import AppKit
import SwiftUI
import StorageCore

/// «Відновити з архіву»: preview of where each archived folder goes back, then the result.
struct RestoreSheet: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let out = model.restoreOutcomes {
                Label("Відновлено", systemImage: "checkmark.seal.fill")
                    .font(.title2.weight(.semibold)).foregroundStyle(.green)
                ForEach(Array(out.enumerated()), id: \.offset) { _, o in
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: o.restored > 0 ? "arrow.uturn.backward.circle.fill" : "equal.circle")
                            .foregroundStyle(o.restored > 0 ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(o.entry.destination.path).font(.callout).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                            Text("повернуто файлів: \(o.restored)" + (o.skipped > 0 ? " · вже були на місці: \(o.skipped)" : ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Text("Архів лишився у «Завантаженнях» — видали його вручну, коли переконаєшся, що все на місці.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack { Spacer(); Button("Готово") { model.showingRestore = false }.keyboardShortcut(.defaultAction) }
            } else {
                Label("Відновити з архіву", systemImage: "arrow.uturn.backward.circle")
                    .font(.title2.weight(.semibold))
                if let f = model.restoreFolder {
                    Text(f.lastPathComponent).font(.headline)
                }
                if let err = model.restoreError {
                    Label(err, systemImage: "xmark.octagon.fill").foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
                if !model.restorePlan.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(model.restorePlan.enumerated()), id: \.offset) { _, e in
                                HStack(alignment: .firstTextBaseline) {
                                    Image(systemName: "doc.zipper").foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(e.zip.lastPathComponent) → \(e.destination.path)")
                                            .font(.callout).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                                        Text("\(e.files) файлів · " + (e.exists ? "папка вже є — докладуться лише відсутні файли"
                                                                                  : "на місці немає — відновиться повністю"))
                                            .font(.caption).foregroundStyle(e.exists ? .orange : .secondary)
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 280)
                    Text("Наявні файли ніколи не перезаписуються. DaVinci має бути закритий.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Скасувати") { model.showingRestore = false }.disabled(model.restoring != nil)
                    Spacer()
                    if model.restoring != nil { ProgressView().controlSize(.small) }
                    Button("Відновити") { model.runRestore() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!model.canRestore)
                        .help(model.resolveRunning ? "Закрий DaVinci, щоб відновлювати" : "")
                }
            }
        }
        .padding(24)
        .frame(width: 600)
    }
}
