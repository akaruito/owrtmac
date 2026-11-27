import SwiftUI

struct AdblockListView: View {
    let client: RPCClient
    let token: String
    let list: AdblockList
    let readOnly: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var original: String?
    @State private var loading = false
    @State private var error: String?
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(list.title).font(.title2.bold())
            Text("Enter one domain per line. Comments beginning with # are allowed. IP addresses, wildcards and regular expressions are not supported.")
                .font(.callout).foregroundStyle(.secondary)
            TextEditor(text: $text).font(.system(.body, design: .monospaced))
                .frame(minHeight: 260).border(.quaternary).disabled(loading || readOnly || original == nil)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if saved { Text("Saved. Reload Adblock for the changes to take effect.").foregroundStyle(.secondary) }
            HStack {
                if loading { ProgressView().controlSize(.small) }
                Spacer()
                Button("Close") { dismiss() }.disabled(loading)
                Button("Save") { Task { await save() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(loading || readOnly || original == nil || text == original || text.utf8.count >= 100_000)
            }
        }.padding(24).frame(minWidth: 560, minHeight: 460)
            .task { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do { let value = try await client.adblockList(token: token, list: list); text = value; original = value; error = nil }
        catch { self.error = error.localizedDescription }
    }

    private func save() async {
        guard let original else { return }
        loading = true
        defer { loading = false }
        do {
            try await client.saveAdblockList(token: token, list: list, original: original, updated: text)
            self.original = text
            error = nil
            saved = true
        } catch { self.error = error.localizedDescription }
    }
}
