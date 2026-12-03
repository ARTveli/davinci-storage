import SwiftUI
import StorageCore

/// «Перевірка сумісності»: read-only checks of DaVinci's on-disk format after an update.
struct CompatibilitySheet: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let checks = model.compatibility
        let allOK = !checks.isEmpty && checks.allSatisfy(\.ok)
        VStack(alignment: .leading, spacing: 14) {
            Label("Перевірка сумісності", systemImage: allOK ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(allOK ? .green : .orange)
            Text("Програма лише читає бази DaVinci — нічого не змінює і не видаляє.")
                .font(.callout).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(checks) { c in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: c.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(c.ok ? .green : .red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.title).font(.headline)
                            Text(c.detail).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            Text(allOK ? "Усе збігається — очищення працює як звичайно."
                       : "Поки є ✗, програма в режимі «неточно»: автовибір і «видалені» вимкнено, нічого зайвого не позначиться.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Сканувати знову") { model.rescan() }.disabled(model.isScanning)
                Spacer()
                Button(allOK ? "Готово" : "Закрити") { model.finishCompatibilityCheck() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 540)
    }
}
