import SwiftUI

struct StartupView: View {
    let client: RPCClient
    let token: String

    @State private var scripts: [InitScript] = []
    @State private var isLoading = false
    @State private var hasLoaded = false
    @State private var error: String?
    @State private var pendingAction: PendingAction?
    @State private var search = ""

    private struct PendingAction: Identifiable {
        let script: InitScript
        let action: InitAction
        var id: String { "\(script.name):\(action.rawValue)" }
    }

    private var filteredScripts: [InitScript] {
        scripts.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Startup").font(.largeTitle.bold())
                    Text("Manage init scripts and their startup settings.").foregroundStyle(.secondary)
                }
                Spacer()
                if isLoading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await load() } }.disabled(isLoading)
            }
            Text("Stopping or disabling essential services can disconnect the router.")
                .font(.callout).foregroundStyle(.secondary)
            TextField("Search init scripts", text: $search)
                .textFieldStyle(.roundedBorder)
            if let error {
                Text(error).foregroundStyle(.red).textSelection(.enabled)
            }
            if hasLoaded && scripts.isEmpty {
                ContentUnavailableViewFallback(title: "No init scripts found", symbol: "gearshape.2")
            } else if hasLoaded && filteredScripts.isEmpty {
                ContentUnavailableViewFallback(title: "No matching init scripts", symbol: "magnifyingglass")
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(filteredScripts) { script in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(script.name).font(.headline)
                                Text(script.priority.map { "Priority \($0)" } ?? "No startup priority")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let running = script.running {
                                Label(running ? "Running" : "Stopped", systemImage: "circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(running ? .green : .secondary)
                            }
                            Text(script.enabled ? "Enabled" : "Disabled")
                                .foregroundStyle(.secondary).frame(width: 70)
                            Menu("Actions") {
                                ForEach(InitAction.allCases, id: \.self) { action in
                                    if action != (script.enabled ? .enable : .disable) {
                                        Button(action.rawValue.capitalized) {
                                            pendingAction = PendingAction(script: script, action: action)
                                        }
                                    }
                                }
                            }.disabled(isLoading)
                        }
                        .padding(12)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
        .task { await load() }
        .alert(item: $pendingAction) { pending in
            Alert(
                title: Text("\(pending.action.rawValue.capitalized) \(pending.script.name)?"),
                message: Text("This action changes the router's service state and may interrupt connectivity."),
                primaryButton: .default(Text(pending.action.rawValue.capitalized)) {
                    Task { await perform(pending) }
                },
                secondaryButton: .cancel()
            )
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            scripts = try await client.initScripts(token: token)
            hasLoaded = true
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func perform(_ pending: PendingAction) async {
        isLoading = true
        do {
            try await client.runInitAction(token: token, name: pending.script.name, action: pending.action)
            scripts = try await client.initScripts(token: token)
            hasLoaded = true
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        isLoading = false
    }
}

private struct ContentUnavailableViewFallback: View {
    let title: String
    let symbol: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.title).foregroundStyle(.secondary)
            Text(title).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity).padding(32)
    }
}
