import SwiftUI

struct UPnPSettingsView: View {
    let client: RPCClient
    let token: String
    @Binding var deadline: Date?
    let onApplied: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var original: UPnPSettings?
    @State private var enabled = false
    @State private var upnp = false
    @State private var natpmp = false
    @State private var secureMode = false
    @State private var loading = false
    @State private var error: String?

    private var hasChanges: Bool {
        guard let original else { return false }
        return enabled != original.enabled || upnp != original.upnp || natpmp != original.natpmp || secureMode != original.secureMode
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("UPnP Settings").font(.title2.bold())
            Toggle("Start mapping service", isOn: $enabled)
            Toggle("Enable UPnP IGD", isOn: $upnp)
            Toggle("Enable PCP / NAT-PMP", isOn: $natpmp)
            Toggle("Secure mode", isOn: $secureMode)
            Text("Secure mode restricts clients to mapping their own addresses. Changes to this service can expose devices on your network.")
                .font(.callout).foregroundStyle(.secondary)
            Text("Confirm changes within 90 seconds or the router will roll them back.")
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
            let value = try await client.upnpSettings(token: token)
            original = value
            enabled = value.enabled
            upnp = value.upnp
            natpmp = value.natpmp
            secureMode = value.secureMode
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func apply() async {
        guard let original, hasChanges else { return }
        loading = true
        defer { loading = false }
        do {
            try await client.stageUPnPSettings(token: token, original: original, enabled: enabled, upnp: upnp, natpmp: natpmp, secureMode: secureMode)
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
