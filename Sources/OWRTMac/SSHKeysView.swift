import SwiftUI

struct SSHKeysView: View {
    let client: RPCClient
    let token: String
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var original: String?
    @State private var loading = false
    @State private var confirmSave = false
    @State private var error: String?
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Authorized SSH Keys").font(.title2.bold())
            Text("Edit the OpenSSH public keys file. Keep one key per line; existing comments and options are preserved.")
                .font(.callout).foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 260).border(.quaternary)
                .disabled(loading || original == nil)
            Text("Changes take effect immediately and cannot be rolled back automatically.")
                .font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if saved { Text("Saved.").foregroundStyle(.secondary) }
            HStack {
                if loading { ProgressView().controlSize(.small) }
                Spacer()
                Button("Close") { dismiss() }.disabled(loading)
                Button("Save…") { confirmSave = true }
                    .disabled(loading || original == nil || text == original)
            }
        }
        .padding(24).frame(minWidth: 560, minHeight: 460)
        .task { await load() }
        .alert("Save authorized keys?", isPresented: $confirmSave) {
            Button("Cancel", role: .cancel) { }
            Button("Save") { Task { await save() } }
        } message: {
            Text("Removing or changing a key may prevent SSH access. This change cannot be rolled back automatically.")
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let value = try await client.authorizedSSHKeys(token: token)
            text = value
            original = value
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func save() async {
        guard let original else { return }
        loading = true
        saved = false
        defer { loading = false }
        do {
            try await client.saveAuthorizedSSHKeys(token: token, original: original, updated: text)
            self.original = text
            error = nil
            saved = true
        } catch {
            self.error = "Could not confirm the save: \(error.localizedDescription). Copy any unsaved edits, then close and reopen the file before trying again."
        }
    }
}
