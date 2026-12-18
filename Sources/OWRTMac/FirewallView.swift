import SwiftUI

struct FirewallView: View {
    let client: RPCClient
    let token: String
    @Binding var deadline: Date?

    @State private var rules: [FirewallRule] = []
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    @State private var query = ""
    @State private var activeAlert: FirewallAlert?
    @State private var editing: FirewallRule?

    private enum FirewallAlert: Identifiable {
        case toggle(FirewallRule)
        case delete(FirewallRule)
        var id: String {
            switch self {
            case .toggle(let rule): "toggle:\(rule.id)"
            case .delete(let rule): "delete:\(rule.id)"
            }
        }
    }
    @State private var newName = ""
    @State private var showingForward = false
    @State private var showingRule = false

    private var filtered: [FirewallRule] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return rules.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) ||
            $0.fields.values.contains(where: { $0.localizedCaseInsensitiveContains(search) }) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Firewall").font(.largeTitle.bold())
                    Text("Configured traffic rules and port forwards.").foregroundStyle(.secondary)
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Menu("Add") {
                    Button("Traffic Rule…") { showingRule = true }
                    Button("Port Forward…") { showingForward = true }
                }.disabled(loading || deadline != nil)
                Button("Refresh") { Task { await load() } }.disabled(loading)
            }
            TextField("Search rules", text: $query).textFieldStyle(.roundedBorder)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if loaded && filtered.isEmpty {
                Text(rules.isEmpty ? "No rules or port forwards found." : "No matching rules.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(32)
            }
            ForEach(filtered) { rule in
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label(rule.name, systemImage: rule.type == "redirect" ? "arrow.triangle.branch" : "shield")
                                .font(.headline)
                            Spacer()
                            Text(rule.enabled ? "Enabled" : "Disabled").foregroundStyle(.secondary)
                            Button(rule.enabled ? "Disable…" : "Enable…") { activeAlert = .toggle(rule) }
                                .disabled(loading || deadline != nil)
                            Menu {
                                Button("Rename…") { newName = rule.name; editing = rule }
                                Button("Delete…", role: .destructive) { activeAlert = .delete(rule) }
                            } label: { Image(systemName: "ellipsis") }
                            .help("Rule actions").disabled(loading || deadline != nil)
                        }
                        Text(rule.type == "redirect" ? "Port forward" : "Traffic rule").font(.caption).foregroundStyle(.secondary)
                        DisclosureGroup("Configuration") {
                            ForEach(rule.fields.keys.sorted(), id: \.self) { key in
                                LabeledContent(key, value: rule.fields[key] ?? "")
                                    .textSelection(.enabled)
                            }
                        }
                    }.padding(4)
                }
            }
        }
        .task { await load() }
        .onChange(of: deadline) { value in if value == nil { Task { await load() } } }
        .sheet(isPresented: $showingRule) {
            TrafficRuleView(client: client, token: token, deadline: $deadline)
        }
        .sheet(isPresented: $showingForward) {
            PortForwardView(client: client, token: token, deadline: $deadline)
        }
        .sheet(item: $editing) { rule in
            VStack(alignment: .leading, spacing: 16) {
                Text("Rename Rule").font(.title2.bold())
                TextField("Name", text: $newName).textFieldStyle(.roundedBorder)
                Text("Confirm the change within 90 seconds or the router will roll it back.").font(.callout).foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("Cancel") { editing = nil }
                    Button("Apply") {
                        let value = newName
                        editing = nil
                        Task { await change(rule, operation: .rename(value)) }
                    }.keyboardShortcut(.defaultAction)
                        .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || newName.utf8.count > 128 || newName == rule.name)
                }
            }.padding(24).frame(width: 420)
        }
        .alert(item: $activeAlert) { alert in
            switch alert {
            case .delete(let rule):
                return Alert(title: Text("Delete firewall rule?"),
                             message: Text("Removing \(rule.name) may expose services or interrupt connectivity. Confirm the change within 90 seconds or the router will roll it back."),
                             primaryButton: .destructive(Text("Delete")) { Task { await change(rule, operation: .delete) } },
                             secondaryButton: .cancel())
            case .toggle(let rule):
                return Alert(title: Text(rule.enabled ? "Disable rule?" : "Enable rule?"),
                             message: Text("Changing firewall rules may expose services or interrupt connectivity. Confirm the change within 90 seconds or the router will roll it back."),
                             primaryButton: .default(Text(rule.enabled ? "Disable" : "Enable")) { Task { await change(rule, operation: .toggle) } },
                             secondaryButton: .cancel())
            }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do { rules = try await client.firewallRules(token: token); loaded = true; error = nil }
        catch { self.error = error.localizedDescription }
    }

    private enum Operation { case toggle, rename(String), delete }

    private func change(_ rule: FirewallRule, operation: Operation) async {
        loading = true
        defer { loading = false }
        error = nil
        do {
            switch operation {
            case .toggle: try await client.stageFirewallEnabled(token: token, rule: rule, enabled: !rule.enabled)
            case .rename(let name): try await client.stageFirewallRename(token: token, rule: rule, name: name)
            case .delete: try await client.stageFirewallRemoval(token: token, rule: rule)
            }
            let limit = Date().addingTimeInterval(90)
            do {
                try await client.applyWithRollback(token: token, timeout: 90)
                deadline = limit
            } catch {
                self.error = "Could not verify whether the change was applied: \(error.localizedDescription). It may be staged or pending rollback. Check the router before trying again."
            }
        } catch { self.error = error.localizedDescription }
    }
}
