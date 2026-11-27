import SwiftUI

struct RebootView: View {
    let client: RPCClient
    let token: String
    let hasPendingChange: Bool

    @State private var confirm = false
    @State private var loading = false
    @State private var requested = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Reboot").font(.largeTitle.bold())
            Text("Restart the router's operating system. Network connections will be interrupted while it restarts.")
                .foregroundStyle(.secondary)
            if hasPendingChange {
                Text("Confirm or revert pending configuration changes before rebooting.").foregroundStyle(.orange)
            }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if requested {
                Label("Reboot requested. Wait for the router to restart, then reconnect from Devices.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            } else {
                HStack {
                    Button("Reboot…") { confirm = true }
                        .disabled(loading || hasPendingChange)
                    if loading { ProgressView().controlSize(.small) }
                }
            }
        }
        .alert("Reboot router?", isPresented: $confirm) {
            Button("Cancel", role: .cancel) { }
            Button("Reboot", role: .destructive) { Task { await reboot() } }
        } message: {
            Text("All network connections through this router will be interrupted. Unsaved changes may be lost.")
        }
    }

    private func reboot() async {
        loading = true
        defer { loading = false }
        do {
            try await client.reboot(token: token)
            requested = true
            error = nil
        } catch {
            self.error = "Could not confirm that the router accepted the reboot request: \(error.localizedDescription)"
        }
    }
}
