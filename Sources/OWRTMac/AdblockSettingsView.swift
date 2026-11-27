import SwiftUI

struct AdblockSettingsView: View {
    let client: RPCClient
    let token: String
    @Binding var deadline: Date?
    let onApplied: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var original: AdblockSettings?
    @State private var enabled = false
    @State private var safeSearch = false
    @State private var debug = false
    @State private var loading = false
    @State private var error: String?

    private var hasChanges: Bool {
        guard let original else { return false }
        return enabled != original.enabled || safeSearch != original.safeSearch || debug != original.debug
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Adblock Settings").font(.title2.bold())
            Toggle("Enable Adblock", isOn: $enabled)
            Toggle("Enable SafeSearch", isOn: $safeSearch)
            Toggle("Verbose debug logging", isOn: $debug)
            Text("These settings require an Adblock service restart to take effect. Confirm the configuration change within 90 seconds or it will be rolled back.")
                .font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if loading { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.disabled(loading)
                Button("Apply") { Task { await apply() } }
                    .keyboardShortcut(.defaultAction).disabled(loading || !hasChanges || deadline != nil)
            }
        }.padding(24).frame(width: 480)
            .task { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let value = try await client.adblockSettings(token: token)
            original = value
            enabled = value.enabled
            safeSearch = value.safeSearch
            debug = value.debug
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func apply() async {
        guard let original, hasChanges else { return }
        loading = true
        defer { loading = false }
        do {
            try await client.stageAdblockSettings(token: token, original: original, enabled: enabled, safeSearch: safeSearch, debug: debug)
            let limit = Date().addingTimeInterval(90)
            do {
                try await client.applyWithRollback(token: token, timeout: 90)
                deadline = limit
                dismiss()
                onApplied()
            } catch {
                self.error = "Could not verify whether the change was applied: \(error.localizedDescription). It may be staged or pending rollback. Check the router before trying again."
            }
        } catch { self.error = error.localizedDescription }
    }
}
