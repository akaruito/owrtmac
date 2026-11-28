import SwiftUI

struct ApplicationServiceView: View {
    let client: RPCClient
    let token: String
    let application: LuCIApplication
    let hasPendingChange: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var scripts: [InitScript] = []
    @State private var selected = ""
    @State private var loading = false
    @State private var loaded = false
    @State private var pending: InitAction?
    @State private var error: String?
    @State private var notice: String?

    private var script: InitScript? { scripts.first { $0.name == selected } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Service: \(application.title)").font(.title2.bold())
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await load() } }.disabled(loading)
            }
            Text("Select the init script for this application. Script names may differ from application names, and not every application has a service.")
                .font(.callout).foregroundStyle(.secondary)
            Picker("Init script", selection: $selected) {
                Text("Select…").tag("")
                ForEach(scripts) { item in Text(item.name).tag(item.name) }
            }.disabled(loading || scripts.isEmpty)
            if loaded && scripts.isEmpty { Text("No init scripts available.").foregroundStyle(.secondary) }
            if let script {
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        LabeledContent("Startup", value: script.enabled ? "Enabled" : "Disabled")
                        if let running = script.running { LabeledContent("Status", value: running ? "Running" : "Stopped") }
                        if let priority = script.priority { LabeledContent("Priority", value: String(priority)) }
                    }.padding(4)
                }
                if !application.readOnly {
                    Menu("Actions") {
                        ForEach(InitAction.allCases, id: \.self) { action in
                            if action != (script.enabled ? .enable : .disable) {
                                Button(action.rawValue.capitalized) { pending = action }
                            }
                        }
                    }.disabled(loading || hasPendingChange)
                }
            }
            if application.readOnly { Text("This application has read-only access.").font(.callout).foregroundStyle(.secondary) }
            if hasPendingChange { Text("Confirm or revert the pending configuration change before managing services.").font(.callout).foregroundStyle(.secondary) }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if let notice { Text(notice).foregroundStyle(.secondary) }
            HStack { Spacer(); Button("Close") { dismiss() }.disabled(loading) }
        }
        .padding(24).frame(width: 540)
        .task { await load() }
        .alert("Run service action?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            Button("Cancel", role: .cancel) { pending = nil }
            Button(pending?.rawValue.capitalized ?? "Run") {
                guard let pending, let script else { return }
                self.pending = nil
                Task { await run(pending, script: script) }
            }
        } message: {
            Text("\(pending?.rawValue.capitalized ?? "Run") \(selected)? This changes the router's service state and may interrupt connectivity.")
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            scripts = try await client.initScripts(token: token)
            if !selected.isEmpty && !scripts.contains(where: { $0.name == selected }) { selected = "" }
            loaded = true
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func run(_ action: InitAction, script: InitScript) async {
        loading = true
        notice = nil
        defer { loading = false }
        do {
            try await client.runApplicationServiceAction(token: token, script: script, action: action)
        } catch {
            self.error = "The action could not be completed or verified: \(error.localizedDescription). Refresh the service status before retrying."
            return
        }
        do {
            scripts = try await client.initScripts(token: token)
            error = nil
            notice = "Action completed."
        } catch {
            self.error = "The action was accepted, but the service status could not be refreshed: \(error.localizedDescription)"
        }
    }
}
