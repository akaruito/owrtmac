import SwiftUI

struct AdblockView: View {
    let client: RPCClient
    let token: String
    let readOnly: Bool
    @Binding var deadline: Date?
    @Environment(\.dismiss) private var dismiss
    @State private var status: AdblockStatus?
    @State private var loading = false
    @State private var error: String?
    @State private var notice: String?
    @State private var pending: AdblockAction?
    @State private var editingList: AdblockList?
    @State private var showingSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Adblock").font(.title2.bold())
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await load() } }.disabled(loading)
            }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if let notice { Text(notice).foregroundStyle(.secondary) }
            if let status {
                GroupBox("Status") {
                    VStack(alignment: .leading, spacing: 8) {
                        LabeledContent("State", value: status.status ?? "—")
                        LabeledContent("Version", value: status.version ?? "—")
                        LabeledContent("Blocked domains", value: status.blockedDomains ?? "—")
                        LabeledContent("DNS backend", value: status.dnsBackend ?? "—")
                        LabeledContent("Active feeds", value: status.activeFeeds?.joined(separator: ", ") ?? "—")
                        LabeledContent("Last run", value: status.lastRun ?? "—")
                    }
                }
            }
            HStack {
                Button("Settings…") { showingSettings = true }.disabled(loading || readOnly || deadline != nil)
                Button("Allowlist…") { editingList = .allowlist }.disabled(loading)
                Button("Blocklist…") { editingList = .blocklist }.disabled(loading)
                Menu("Actions") {
                    ForEach(AdblockAction.allCases, id: \.self) { action in
                        Button(action.rawValue.capitalized) { pending = action }
                    }
                }.disabled(loading || readOnly)
                if readOnly { Text("Read-only access").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Button("Close") { dismiss() }
            }
        }.padding(24).frame(minWidth: 480)
            .task { await load() }
            .sheet(isPresented: $showingSettings) {
                AdblockSettingsView(client: client, token: token, deadline: $deadline, onApplied: { dismiss() })
            }
            .sheet(item: $editingList) { list in
                AdblockListView(client: client, token: token, list: list, readOnly: readOnly)
            }
            .alert("Run Adblock action?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
                Button("Cancel", role: .cancel) { pending = nil }
                Button("Run") {
                    if let action = pending { pending = nil; Task { await run(action) } }
                }
            } message: {
                Text("This can interrupt DNS filtering. The router's Adblock service will receive the selected action.")
            }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do { status = try await client.adblockStatus(token: token); error = nil }
        catch { self.error = error.localizedDescription }
    }

    private func run(_ action: AdblockAction) async {
        loading = true
        defer { loading = false }
        do {
            try await client.adblockAction(token: token, action: action)
            notice = "Action requested. Refresh to check the resulting status."
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
