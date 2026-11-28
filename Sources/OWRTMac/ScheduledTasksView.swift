import SwiftUI

struct ScheduledTasksView: View {
    let client: RPCClient
    let token: String
    @State private var text = ""
    @State private var original: CrontabSnapshot?
    @State private var loading = false
    @State private var confirmSave = false
    @State private var notice: String?
    @State private var error: String?
    @State private var canRetryReload = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Scheduled Tasks").font(.largeTitle.bold())
            Text("Edit the root crontab. Each task runs as root on the router.")
                .foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 300).border(.quaternary)
                .disabled(loading || original == nil || original?.unverifiedEmpty == true)
            Text("Changes take effect after cron reloads and cannot be rolled back automatically.")
                .font(.callout).foregroundStyle(.secondary)
            if original?.unverifiedEmpty == true {
                Text("The router returned no data and the file could not be verified. Editing is unavailable until the file can be read.")
                    .font(.callout).foregroundStyle(.orange)
            }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if let notice { Text(notice).foregroundStyle(.secondary) }
            HStack {
                if loading { ProgressView().controlSize(.small) }
                if original?.unverifiedEmpty == true { Button("Retry Loading") { Task { await load() } }.disabled(loading) }
                if canRetryReload { Button("Retry Reload") { Task { await reload() } }.disabled(loading) }
                Spacer()
                Button("Save…") { confirmSave = true }
                    .disabled(loading || original == nil || original?.unverifiedEmpty == true || text == original?.text)
            }
        }
        .task { await load() }
        .alert("Save scheduled tasks?", isPresented: $confirmSave) {
            Button("Cancel", role: .cancel) { }
            Button("Save") { Task { await save() } }
        } message: {
            Text("Tasks execute commands as root. Saving changes the file immediately and cannot be rolled back automatically.")
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let value = try await client.crontab(token: token)
            original = value
            text = value.text
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func save() async {
        guard let original else { return }
        loading = true
        defer { loading = false }
        error = nil
        notice = nil
        let updated = text.isEmpty || text.hasSuffix("\n") ? text : text + "\n"
        do {
            try await client.saveCrontab(token: token, original: original, updated: updated)
            self.original = CrontabSnapshot(text: updated, unverifiedEmpty: false)
            text = updated
        } catch {
            self.error = "Could not confirm the save: \(error.localizedDescription). Copy any unsaved edits, then reopen this section before trying again."
            return
        }
        await reloadCron()
    }

    private func reload() async {
        loading = true
        defer { loading = false }
        await reloadCron()
    }

    private func reloadCron() async {
        do {
            try await client.reloadCron(token: token)
            canRetryReload = false
            error = nil
            notice = "Saved and reloaded."
        } catch {
            canRetryReload = true
            notice = nil
            self.error = "The file was saved, but cron reload could not be confirmed: \(error.localizedDescription)"
        }
    }
}
