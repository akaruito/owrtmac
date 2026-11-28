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
    @State private var activeSheet: ApplicationSheet?

    private enum ApplicationSheet: Identifiable {
        case native(LuCIApplication)
        case configuration(LuCIApplication)
        case service(LuCIApplication)

        var id: String {
            switch self {
            case .native(let app): "native/\(app.id)"
            case .configuration(let app): "configuration/\(app.id)"
            case .service(let app): "service/\(app.id)"
            }
        }
    }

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
                        if application.id == "services/upnp" || application.id == "network/sqm" {
                            Button("Open") { activeSheet = .native(application) }
                        }
                        Button("Configuration…") { activeSheet = .configuration(application) }
                        Button("Service…") { activeSheet = .service(application) }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                }
                if !applications.isEmpty {
                    Text("Configuration opens a native UCI editor. Select the configuration used by the application; some actions and settings may require dedicated controls.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .task { await load() }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .native(let application):
                if application.id == "services/upnp" {
                    UPnPView(client: client, token: token, readOnly: application.readOnly, deadline: $deadline)
                } else if application.id == "network/sqm" {
                    SQMView(client: client, token: token, readOnly: application.readOnly, deadline: $deadline)
                }
            case .configuration(let application):
                UCIConfigurationView(client: client, token: token, application: application, deadline: $deadline)
            case .service(let application):
                ApplicationServiceView(client: client, token: token, application: application, hasPendingChange: deadline != nil)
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
