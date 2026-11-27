import SwiftUI

struct UCIConfigurationView: View {
    let client: RPCClient
    let token: String
    let application: LuCIApplication
    @Binding var deadline: Date?
    @Environment(\.dismiss) private var dismiss
    @State private var configurations: [String] = []
    @State private var configuration = ""
    @State private var sections: [UCISection] = []
    @State private var loadedConfiguration: String?
    @State private var loading = false
    @State private var error: String?
    @State private var editing: UCIEditSelection?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Configuration: \(application.title)").font(.title2.bold())
                Spacer()
                if loading { ProgressView().controlSize(.small) }
            }
            Text("Select the UCI configuration used by this application. These are raw values; available options and actions depend on the installed service.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Picker("Configuration", selection: $configuration) {
                    Text("Select…").tag("")
                    ForEach(configurations, id: \.self) { Text($0).tag($0) }
                }.disabled(loading)
                Button("Load") { Task { await loadSections() } }
                    .disabled(loading || configuration.isEmpty)
            }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if let loadedConfiguration {
                Text("Configuration: \(loadedConfiguration)").font(.headline)
                if sections.isEmpty { Text("No sections found.").foregroundStyle(.secondary) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(sections) { section in
                            GroupBox("\(section.type) · \(section.id)") {
                                if section.options.isEmpty {
                                    Text("No editable values.").foregroundStyle(.secondary)
                                } else {
                                    ForEach(section.options) { option in
                                        HStack {
                                            Text(option.name)
                                            Spacer()
                                            switch option.value {
                                            case .string: Text("String").foregroundStyle(.secondary)
                                            case .list(let entries): Text("List · \(entries.count)").foregroundStyle(.secondary)
                                            }
                                            Button(application.readOnly ? "View…" : "Edit…") {
                                                editing = UCIEditSelection(section: section, option: option)
                                            }.disabled(loading || deadline != nil)
                                        }.padding(.vertical, 3)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            HStack { Spacer(); Button("Close") { dismiss() } }
        }
        .padding(24).frame(minWidth: 580, minHeight: 450)
        .task { await loadConfigurations() }
        .sheet(item: $editing) { selection in
            if let loadedConfiguration {
                UCIOptionView(client: client, token: token, config: loadedConfiguration, selection: selection,
                              readOnly: application.readOnly, deadline: $deadline, onApplied: { dismiss() })
            }
        }
    }

    private func loadConfigurations() async {
        loading = true
        defer { loading = false }
        do { configurations = try await client.uciConfigurations(token: token); error = nil }
        catch { self.error = error.localizedDescription }
    }

    private func loadSections() async {
        let name = configuration
        loading = true
        defer { loading = false }
        do { sections = try await client.uciSections(token: token, config: name); loadedConfiguration = name; error = nil }
        catch { sections = []; loadedConfiguration = nil; self.error = error.localizedDescription }
    }
}

private struct UCIEditSelection: Identifiable {
    let section: UCISection
    let option: UCIOption
    var id: String { section.id + "/" + option.name }
}

private struct UCIOptionView: View {
    let client: RPCClient
    let token: String
    let config: String
    let selection: UCIEditSelection
    let readOnly: Bool
    @Binding var deadline: Date?
    let onApplied: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var entries: [String] = []
    @State private var loading = false
    @State private var confirming = false
    @State private var error: String?

    private var value: UCIOptionValue {
        switch selection.option.value {
        case .string: .string(text)
        case .list: .list(entries)
        }
    }

    private var sensitive: Bool {
        let name = selection.option.name.lowercased()
        return ["password", "passwd", "secret", "key", "token"].contains { name.contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(selection.option.name).font(.title2.bold())
            Text("\(config) · \(selection.section.id)").foregroundStyle(.secondary)
            switch selection.option.value {
            case .string:
                if sensitive { SecureField("Value", text: $text).textFieldStyle(.roundedBorder) }
                else { TextField("Value", text: $text).textFieldStyle(.roundedBorder) }
            case .list:
                ScrollView {
                    VStack {
                        ForEach(entries.indices, id: \.self) { index in
                            HStack {
                                if sensitive { SecureField("Value", text: $entries[index]) }
                                else { TextField("Value", text: $entries[index]) }
                                Button("Remove") { entries.remove(at: index) }.disabled(readOnly || entries.count <= 1)
                            }
                        }
                        Button("Add Entry") { entries.append("") }.disabled(readOnly)
                    }.textFieldStyle(.roundedBorder)
                }.frame(maxHeight: 240)
            }
            Text("Changes apply to this UCI value. Confirm within 90 seconds or the router will roll them back. Some applications need additional actions to reload their configuration.")
                .font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if loading { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.disabled(loading)
                Button("Apply…") { confirming = true }
                    .disabled(loading || readOnly || deadline != nil || value == selection.option.value)
            }
        }
        .padding(24).frame(width: 500)
        .disabled(loading)
        .onAppear {
            switch selection.option.value {
            case .string(let value): text = value
            case .list(let values): entries = values
            }
        }
        .alert("Apply configuration change?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) { }
            Button("Apply") { Task { await apply() } }
        } message: {
            Text("Changing raw configuration can affect the service or router connection.")
        }
    }

    private func apply() async {
        loading = true
        defer { loading = false }
        do {
            try await client.stageUCIOption(token: token, config: config, section: selection.section, option: selection.option, updated: value)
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
