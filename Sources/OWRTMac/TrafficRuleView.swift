import SwiftUI

struct TrafficRuleView: View {
    let client: RPCClient
    let token: String
    @Binding var deadline: Date?
    @Environment(\.dismiss) private var dismiss
    @State private var zones: [String] = []
    @State private var name = ""
    @State private var source = ""
    @State private var destination = ""
    @State private var port = ""
    @State private var tcp = true
    @State private var udp = false
    @State private var target = "ACCEPT"
    @State private var loading = false
    @State private var error: String?

    private var rule: NewTrafficRule {
        NewTrafficRule(name: name, sourceZone: source, destinationZone: destination, port: port,
                       protocols: (tcp ? ["tcp"] : []) + (udp ? ["udp"] : []), target: target)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add Traffic Rule").font(.title2.bold())
            Form {
                TextField("Name", text: $name)
                Picker("Source zone", selection: $source) {
                    Text("Select a zone").tag("")
                    ForEach(zones, id: \.self) { Text($0).tag($0) }
                }
                Picker("Destination", selection: $destination) {
                    Text("This router").tag("")
                    ForEach(zones, id: \.self) { Text($0).tag($0) }
                }
                TextField("Destination port", text: $port)
                HStack { Text("Protocol"); Toggle("TCP", isOn: $tcp); Toggle("UDP", isOn: $udp) }
                Picker("Action", selection: $target) {
                    Text("Accept").tag("ACCEPT")
                    Text("Reject").tag("REJECT")
                    Text("Drop").tag("DROP")
                }
            }
            Text("A firewall rule can expose services or interrupt access. Confirm the change within 90 seconds or the router will roll it back.")
                .font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if loading { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.disabled(loading)
                Button("Apply") { Task { await apply() } }
                    .keyboardShortcut(.defaultAction).disabled(loading || !rule.isValid)
            }
        }.padding(24).frame(width: 480)
            .task {
                loading = true
                defer { loading = false }
                do { zones = try await client.firewallZones(token: token) }
                catch { self.error = error.localizedDescription }
            }
    }

    private func apply() async {
        loading = true
        defer { loading = false }
        error = nil
        do {
            try await client.stageTrafficRule(token: token, rule: rule)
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
