import SwiftUI

struct ApplicationsView: View {
    let client: RPCClient
    let token: String
    let username: String
    let password: String
    @Binding var deadline: Date?
    let category: LuCIApplication.Category

    @State private var applications: [LuCIApplication] = []
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    @State private var selected: LuCIApplication?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(category == .services ? "Services" : category == .vpn ? "VPN" : "Network Apps").font(.largeTitle.bold())
                    Text("Applications available in LuCI on this router.").foregroundStyle(.secondary)
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await load() } }.disabled(loading)
            }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if loaded && applications.isEmpty {
                Text("No applications are available in this section.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(32)
            } else {
                ForEach(applications) { application in
                    HStack(spacing: 12) {
                        Image(systemName: category == .vpn ? "lock.shield" : "puzzlepiece.extension")
                            .font(.title3).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(application.title).font(.headline)
                            Text(application.readOnly ? "Read-only access" : "Available in LuCI")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if application.id == "services/adblock" || application.id == "services/upnp" || application.id == "network/sqm" {
                            Button("Open") { selected = application }
                        }
                        if let url = client.luciURL(for: application) {
                            Link("Open in LuCI", destination: url)
                                .help("Open this application in your browser")
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                }
                if !applications.isEmpty {
                    Text("Some applications open in your browser until native controls are available. You may need to sign in to LuCI separately.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .task { await load() }
        .sheet(item: $selected) { application in
            if application.id == "services/upnp" {
                UPnPView(client: client, token: token, readOnly: application.readOnly, deadline: $deadline)
            } else if application.id == "network/sqm" {
                SQMView(client: client, token: token, readOnly: application.readOnly, deadline: $deadline)
            } else {
                AdblockView(client: client, token: token, readOnly: application.readOnly, deadline: $deadline)
            }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            applications = try await client.luciApplications(username: username, password: password)
                .filter { $0.category == category }
            loaded = true
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
