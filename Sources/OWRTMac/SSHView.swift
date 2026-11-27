import SwiftUI

struct SSHView: View {
    let client: RPCClient
    let token: String
    let interfaces: [String]
    @Binding var deadline: Date?
    @State private var instances: [SSHInstance] = []
    @State private var editing: SSHInstance?
    @State private var removing: SSHInstance?
    @State private var showingKeys = false
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("SSH Access").font(.largeTitle.bold())
                    Text("Manage Dropbear instances on this router.").foregroundStyle(.secondary)
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Authorized Keys…") { showingKeys = true }
                Button("Refresh") { Task { await load() } }.disabled(loading)
                Button("Add Instance") { Task { await changeInstance(removing: nil) } }
                    .disabled(loading || !loaded || deadline != nil)
            }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if loaded && instances.isEmpty { Text("No SSH instances found.").foregroundStyle(.secondary) }
            ForEach(instances) { instance in
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(instance.id).font(.headline)
                            Spacer()
                            Text(instance.enabled ? "Enabled" : "Disabled").foregroundStyle(.secondary)
                            Button("Edit…") { editing = instance }.disabled(loading || deadline != nil)
                            Button("Remove…", role: .destructive) { removing = instance }.disabled(loading || deadline != nil)
                        }
                        LabeledContent("Port", value: instance.port)
                        switch instance.binding {
                        case .all: LabeledContent("Interface", value: "All interfaces")
                        case .addresses(let name): LabeledContent("Interface addresses", value: name)
                        case .direct(let name): LabeledContent("Direct interface", value: name)
                        }
                        LabeledContent("Password authentication", value: instance.passwordAuth ? "Enabled" : "Disabled")
                    }.padding(4)
                }
            }
        }
        .task { await load() }
        .onChange(of: deadline) { value in if value == nil { Task { await load() } } }
        .alert(item: $removing) { instance in
            Alert(title: Text("Remove SSH instance?"),
                  message: Text("Removing this instance may disconnect SSH clients. The router will roll back the change after 90 seconds unless confirmed."),
                  primaryButton: .destructive(Text("Remove")) { Task { await changeInstance(removing: instance) } },
                  secondaryButton: .cancel())
        }
        .sheet(item: $editing) { instance in
            SSHEditView(client: client, token: token, instance: instance, interfaces: interfaces, deadline: $deadline)
        }
        .sheet(isPresented: $showingKeys) {
            SSHKeysView(client: client, token: token)
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do { instances = try await client.sshInstances(token: token); loaded = true; error = nil }
        catch { self.error = error.localizedDescription }
    }

    private func changeInstance(removing instance: SSHInstance?) async {
        loading = true
        error = nil
        defer { loading = false }
        do {
            if let instance { try await client.stageRemoveSSHInstance(token: token, instance: instance) }
            else { try await client.stageNewSSHInstance(token: token) }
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

private struct SSHEditView: View {
    let client: RPCClient
    let token: String
    let instance: SSHInstance
    let interfaces: [String]
    @Binding var deadline: Date?
    @Environment(\.dismiss) private var dismiss
    @State private var enabled = false
    @State private var port = ""
    @State private var passwordAuth = false
    @State private var rootPasswordAuth = false
    @State private var gatewayPorts = false
    @State private var selectedInterface = ""
    @State private var direct = false
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit SSH Instance").font(.title2.bold())
            Toggle("Enable instance", isOn: $enabled)
            TextField("Port", text: $port).textFieldStyle(.roundedBorder)
            Picker("Interface", selection: $selectedInterface) {
                Text("All interfaces").tag("")
                if !selectedInterface.isEmpty && !interfaces.contains(selectedInterface) {
                    Text(selectedInterface + " (unavailable)").tag(selectedInterface)
                }
                ForEach(interfaces, id: \.self) { name in Text(name).tag(name) }
            }
            if !selectedInterface.isEmpty {
                Toggle("Bind directly to interface", isOn: $direct)
                Text("When disabled, SSH listens on the interface's addresses instead.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Toggle("Password authentication", isOn: $passwordAuth)
            Toggle("Allow root password login", isOn: $rootPasswordAuth)
            Toggle("Allow remote access to forwarded ports", isOn: $gatewayPorts)
            Text("Changes may affect SSH access. Confirm them within 90 seconds or the router will roll them back.")
                .font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if loading { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.disabled(loading)
                Button("Apply") { Task { await apply() } }
                    .keyboardShortcut(.defaultAction).disabled(loading || deadline != nil)
            }
        }.padding(24).frame(width: 460)
            .onAppear {
                enabled = instance.enabled; port = instance.port; passwordAuth = instance.passwordAuth
                rootPasswordAuth = instance.rootPasswordAuth; gatewayPorts = instance.gatewayPorts
                switch instance.binding {
                case .all: selectedInterface = ""; direct = false
                case .addresses(let name): selectedInterface = name; direct = false
                case .direct(let name): selectedInterface = name; direct = true
                }
            }
    }

    private func apply() async {
        let binding: SSHBinding = selectedInterface.isEmpty ? .all : (direct ? .direct(selectedInterface) : .addresses(selectedInterface))
        guard enabled != instance.enabled || port != instance.port || passwordAuth != instance.passwordAuth ||
                rootPasswordAuth != instance.rootPasswordAuth || gatewayPorts != instance.gatewayPorts || binding != instance.binding else { dismiss(); return }
        loading = true
        defer { loading = false }
        do {
            try await client.stageSSHInstance(token: token, original: instance, enabled: enabled, port: port,
                                              passwordAuth: passwordAuth, rootPasswordAuth: rootPasswordAuth, gatewayPorts: gatewayPorts, binding: binding)
            let limit = Date().addingTimeInterval(90)
            do {
                try await client.applyWithRollback(token: token, timeout: 90)
                deadline = limit
                dismiss()
            } catch {
                self.error = "Could not verify whether the change was applied: \(error.localizedDescription). It may be staged or pending rollback. Check the router before trying again."
            }
        } catch { self.error = error.localizedDescription }
    }
}
