import SwiftUI

struct UCIConfigurationView: View {
    let client: RPCClient
    let token: String
    let title: String
    let suggestedConfiguration: String?
    let readOnly: Bool
    let suggestionIsInferred: Bool
    @Binding var deadline: Date?
    @Environment(\.dismiss) private var dismiss
    @State private var configurations: [String] = []
    @State private var configuration = ""
    @State private var sections: [UCISection] = []
    @State private var loadedConfiguration: String?
    @State private var loading = false
    @State private var error: String?
    @State private var configurationListUnavailable = false
    @State private var editing: UCIEditSelection?
    @State private var adding: UCISection?
    @State private var addingSection = false
    @State private var activeAlert: UCIAlert?

    private enum UCIAlert: Identifiable {
        case removeOption(UCIEditSelection)
        case removeSection(UCISection)
        var id: String {
            switch self {
            case .removeOption(let sel): "opt:\(sel.id)"
            case .removeSection(let sec): "sec:\(sec.id)"
            }
        }
    }

    init(client: RPCClient, token: String, application: LuCIApplication, deadline: Binding<Date?>) {
        self.client = client
        self.token = token
        self.title = application.title
        self.suggestedConfiguration = application.configurationSuggestion
        self.readOnly = application.readOnly
        self.suggestionIsInferred = true
        self._deadline = deadline
    }

    init(client: RPCClient, token: String, title: String, configuration: String, deadline: Binding<Date?>) {
        self.client = client
        self.token = token
        self.title = title
        self.suggestedConfiguration = configuration
        self.readOnly = false
        self.suggestionIsInferred = false
        self._deadline = deadline
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Configuration: \(title)").font(.title2.bold())
                Spacer()
                if loading { ProgressView().controlSize(.small) }
            }
            Text("Enter or select a UCI configuration. These are raw values; available options and actions depend on the router configuration and your access permissions.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                TextField("Configuration name", text: $configuration)
                    .textFieldStyle(.roundedBorder).disabled(loading)
                if !configurations.isEmpty {
                    Menu {
                        ForEach(configurations, id: \.self) { name in
                            Button(name) { configuration = name }
                        }
                    } label: { Image(systemName: "chevron.down") }
                        .help("Choose a configuration").disabled(loading)
                }
                Button("Load") { Task { await loadSections() } }
                    .disabled(loading || configuration.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if suggestionIsInferred && configuration == suggestedConfiguration {
                Text("Suggested from the application menu name. Verify that this is the correct configuration before loading it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if configurationListUnavailable {
                Text("The router did not provide a configuration list. Enter the name manually.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if let loadedConfiguration {
                HStack {
                    Text("Configuration: \(loadedConfiguration)").font(.headline)
                    Spacer()
                    if !readOnly {
                        Button("Add Section…") { addingSection = true }.disabled(loading || deadline != nil)
                    }
                }
                if sections.isEmpty { Text("No sections found.").foregroundStyle(.secondary) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(sections) { section in
                            GroupBox("\(section.type) · \(section.id)") {
                                VStack(alignment: .leading) {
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
                                                Button(readOnly ? "View…" : "Edit…") {
                                                    editing = UCIEditSelection(section: section, option: option)
                                                }.disabled(loading || deadline != nil)
                                                if !readOnly {
                                                    Button("Remove…", role: .destructive) {
                                                        activeAlert = .removeOption(UCIEditSelection(section: section, option: option))
                                                    }.disabled(loading || deadline != nil)
                                                }
                                            }.padding(.vertical, 3)
                                        }
                                    }
                                    if !readOnly {
                                        HStack {
                                            Button("Add Option…") { adding = section }
                                            Spacer()
                                            Button("Remove Section…", role: .destructive) { activeAlert = .removeSection(section) }
                                        }.disabled(loading || deadline != nil)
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
        .task {
            if configuration.isEmpty { configuration = suggestedConfiguration ?? "" }
            await loadConfigurations()
            if !suggestionIsInferred && !configuration.isEmpty { await loadSections() }
        }
        .sheet(item: $editing) { selection in
            if let loadedConfiguration {
                UCIOptionView(client: client, token: token, config: loadedConfiguration, selection: selection,
                              readOnly: readOnly, deadline: $deadline, onApplied: { dismiss() })
            }
        }
        .sheet(item: $adding) { section in
            if let loadedConfiguration {
                UCIAddOptionView(client: client, token: token, config: loadedConfiguration, section: section,
                                 deadline: $deadline, onApplied: { dismiss() })
            }
        }
        .sheet(isPresented: $addingSection) {
            if let loadedConfiguration {
                UCIAddSectionView(client: client, token: token, config: loadedConfiguration, sections: sections,
                                  deadline: $deadline, onApplied: { dismiss() })
            }
        }
        .alert(item: $activeAlert) { alert in
            switch alert {
            case .removeOption(let selection):
                return Alert(title: Text("Remove option?"),
                             message: Text("Removing \(selection.option.name) may affect the service. The router will roll back the change after 90 seconds unless confirmed."),
                             primaryButton: .destructive(Text("Remove")) { Task { await remove(selection) } },
                             secondaryButton: .cancel())
            case .removeSection(let section):
                return Alert(title: Text("Remove section?"),
                             message: Text("Removing \(section.id) also removes its options and may affect the service. The router will roll back the change after 90 seconds unless confirmed."),
                             primaryButton: .destructive(Text("Remove")) { Task { await removeSection(section) } },
                             secondaryButton: .cancel())
            }
        }
    }

    private func loadConfigurations() async {
        loading = true
        defer { loading = false }
        do { configurations = try await client.uciConfigurations(token: token); configurationListUnavailable = false }
        catch { configurationListUnavailable = true }
    }

    private func loadSections() async {
        let name = configuration.trimmingCharacters(in: .whitespacesAndNewlines)
        loading = true
        defer { loading = false }
        do { sections = try await client.uciSections(token: token, config: name); loadedConfiguration = name; error = nil }
        catch { sections = []; loadedConfiguration = nil; self.error = error.localizedDescription }
    }

    private func remove(_ selection: UCIEditSelection) async {
        guard let loadedConfiguration else { return }
        loading = true
        defer { loading = false }
        do {
            try await client.stageRemoveUCIOption(token: token, config: loadedConfiguration, section: selection.section, option: selection.option)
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

    private func removeSection(_ section: UCISection) async {
        guard let loadedConfiguration else { return }
        loading = true
        defer { loading = false }
        do {
            try await client.stageRemoveUCISection(token: token, config: loadedConfiguration, section: section)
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

private struct UCIEditSelection: Identifiable {
    let section: UCISection
    let option: UCIOption
    var id: String { section.id + "/" + option.name }
}

private struct UCIAddSectionView: View {
    let client: RPCClient
    let token: String
    let config: String
    let sections: [UCISection]
    @Binding var deadline: Date?
    let onApplied: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var type = ""
    @State private var name = ""
    @State private var loading = false
    @State private var confirming = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add UCI Section").font(.title2.bold())
            Text(config).foregroundStyle(.secondary)
            TextField("Section type", text: $type).textFieldStyle(.roundedBorder)
            TextField("Section name (optional)", text: $name).textFieldStyle(.roundedBorder)
            Text("Leave the name empty for an anonymous section. Use a section type supported by this service. Confirm within 90 seconds or the router will roll back the change.")
                .font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if loading { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.disabled(loading)
                Button("Apply…") { confirming = true }.disabled(loading || type.isEmpty || deadline != nil)
            }
        }
        .padding(24).frame(width: 480)
        .alert("Add configuration section?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) { }
            Button("Apply") { Task { await apply() } }
        } message: { Text("Changing raw configuration can affect the service or router connection.") }
    }

    private func apply() async {
        loading = true
        defer { loading = false }
        do {
            try await client.stageNewUCISection(token: token, config: config, original: sections, type: type, name: name.isEmpty ? nil : name)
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

private struct UCIAddOptionView: View {
    let client: RPCClient
    let token: String
    let config: String
    let section: UCISection
    @Binding var deadline: Date?
    let onApplied: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var text = ""
    @State private var list = false
    @State private var loading = false
    @State private var confirming = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add UCI Option").font(.title2.bold())
            Text("\(config) · \(section.id)").foregroundStyle(.secondary)
            TextField("Option name", text: $name).textFieldStyle(.roundedBorder)
            Picker("Type", selection: $list) {
                Text("String").tag(false)
                Text("List").tag(true)
            }.pickerStyle(.segmented)
            if ["password", "passwd", "secret", "key", "token"].contains(where: { name.lowercased().contains($0) }) {
                SecureField(list ? "First list entry" : "Value", text: $text).textFieldStyle(.roundedBorder)
            } else {
                TextField(list ? "First list entry" : "Value", text: $text).textFieldStyle(.roundedBorder)
            }
            Text("Use an option supported by this service. Confirm the change within 90 seconds or the router will roll it back.")
                .font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if loading { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.disabled(loading)
                Button("Apply…") { confirming = true }
                    .disabled(loading || name.isEmpty || deadline != nil)
            }
        }
        .padding(24).frame(width: 480)
        .alert("Add configuration option?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) { }
            Button("Apply") { Task { await apply() } }
        } message: { Text("Changing raw configuration can affect the service or router connection.") }
    }

    private func apply() async {
        loading = true
        defer { loading = false }
        do {
            try await client.stageNewUCIOption(token: token, config: config, section: section, name: name, value: list ? .list([text]) : .string(text))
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
