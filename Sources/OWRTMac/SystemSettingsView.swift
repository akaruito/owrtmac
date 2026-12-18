import SwiftUI

struct SystemSettingsView: View {
    let client: RPCClient
    let token: String
    let username: String
    let onPasswordChanged: (String) -> Void

    @State private var settings: SystemSettings?
    @State private var hostname = ""
    @State private var loading = false
    @State private var error: String?
    @State private var notice: String?
    @Binding var rollbackDeadline: Date?
    @State private var showApplyConfirmation = false
    @State private var showTimeConfirmation = false
    @State private var routerTime: Date?
    @State private var timeError: String?
    @State private var zoneError: String?
    @State private var zones: [RouterTimeZone] = []
    @State private var selectedZone = ""
    @State private var showZoneConfirmation = false
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var showPasswordConfirmation = false

    init(client: RPCClient, token: String, username: String = "root",
         rollbackDeadline: Binding<Date?>, onPasswordChanged: @escaping (String) -> Void = { _ in }) {
        self.client = client
        self.token = token
        self.username = username
        self._rollbackDeadline = rollbackDeadline
        self.onPasswordChanged = onPasswordChanged
    }

    private var validHostname: Bool {
        let labels = hostname.split(separator: ".", omittingEmptySubsequences: false)
        return !hostname.isEmpty && hostname.utf8.count <= 253 && labels.allSatisfy { label in
            !label.isEmpty && label.utf8.count <= 63 && label.first != "-" && label.last != "-" &&
            label.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("General Settings").font(.largeTitle.bold())
            Text("Configure the router's system identity.").foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if let notice { Text(notice).foregroundStyle(.secondary) }
            GroupBox("Router Time") {
                VStack(alignment: .leading, spacing: 10) {
                    if let routerTime {
                        LabeledContent("Local time", value: formatRouterTime(routerTime))
                    } else {
                        Text("Router time unavailable").foregroundStyle(.secondary)
                    }
                    if let timeError { Text(timeError).foregroundStyle(.red).textSelection(.enabled) }
                    HStack {
                        Button("Refresh Time") { Task { await loadTime() } }.disabled(loading)
                        Button("Sync with Mac…") { showTimeConfirmation = true }.disabled(loading)
                    }
                }.padding(.vertical, 4)
            }
            GroupBox("Time Zone") {
                VStack(alignment: .leading, spacing: 10) {
                    if let zoneError { Text(zoneError).foregroundStyle(.red).textSelection(.enabled) }
                    if !zones.isEmpty {
                        Picker("Time zone", selection: $selectedZone) {
                            if !selectedZone.isEmpty && !zones.contains(where: { $0.name == selectedZone }) {
                                Text(selectedZone).tag(selectedZone)
                            }
                            ForEach(zones) { zone in Text(zone.name).tag(zone.name) }
                        }.disabled(loading || rollbackDeadline != nil)
                        HStack {
                            Spacer()
                            Button("Apply Time Zone…") { showZoneConfirmation = true }
                                .disabled(loading || rollbackDeadline != nil || selectedZone == settings?.zoneName || !zones.contains(where: { $0.name == selectedZone }))
                        }
                    } else if zoneError == nil {
                        Text("No time zones available.").foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 4)
            }
            GroupBox("Hostname") {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Hostname", text: $hostname)
                        .textFieldStyle(.roundedBorder).disabled(settings == nil || rollbackDeadline != nil || loading)
                    Text("Use letters, numbers, hyphens and dots. Each label must begin and end with a letter or number.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        if loading { ProgressView().controlSize(.small) }
                        Spacer()
                        Button("Apply…") { showApplyConfirmation = true }
                            .disabled(loading || rollbackDeadline != nil || !validHostname || hostname == settings?.hostname)
                    }
                }.padding(.vertical, 4)
            }
            GroupBox("Account Password (\(username))") {
                VStack(alignment: .leading, spacing: 10) {
                    SecureField("New password", text: $newPassword).textFieldStyle(.roundedBorder)
                    SecureField("Confirm password", text: $confirmPassword).textFieldStyle(.roundedBorder)
                    Text("Updates the router account password immediately and updates the saved Keychain credential.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Spacer()
                        Button("Change Password…") { showPasswordConfirmation = true }
                            .disabled(loading || newPassword.isEmpty || newPassword != confirmPassword)
                    }
                }.padding(.vertical, 4)
            }
        }
        .task { await load() }
        .onChange(of: rollbackDeadline) { deadline in
            if deadline == nil { Task { await load() } }
        }
        .alert("Apply time zone?", isPresented: $showZoneConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Apply") { Task { await applyZone() } }
        } message: {
            Text("The change will be rolled back after 90 seconds unless you confirm it.")
        }
        .alert("Sync router time?", isPresented: $showTimeConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Sync") { Task { await syncTime() } }
        } message: {
            Text("This immediately sets the router's clock to the current time on this Mac.")
        }
        .alert("Apply hostname?", isPresented: $showApplyConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Apply") { Task { await apply() } }
        } message: {
            Text("The change will be rolled back automatically after 90 seconds unless you confirm it.")
        }
        .alert("Change password?", isPresented: $showPasswordConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Change Password", role: .destructive) { Task { await updatePassword() } }
        } message: {
            Text("Set a new password for \(username) on the router? This takes effect immediately.")
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let value = try await client.systemSettings(token: token)
            settings = value
            hostname = value.hostname
            selectedZone = value.zoneName ?? ""
            error = nil
        } catch { self.error = error.localizedDescription }
        await loadTime()
        do { zones = try await client.timeZones(token: token); zoneError = nil }
        catch { zoneError = error.localizedDescription }
    }

    private func applyZone() async {
        guard let settings, let zone = zones.first(where: { $0.name == selectedZone }) else { return }
        loading = true
        defer { loading = false }
        error = nil
        do {
            try await client.stageTimeZone(token: token, section: settings.section, zone: zone)
            let deadline = Date().addingTimeInterval(90)
            do {
                try await client.applyWithRollback(token: token, timeout: 90)
                rollbackDeadline = deadline
            } catch {
                self.error = "Could not verify whether the change was applied: \(error.localizedDescription). It may still be staged, or it may have been applied with a rollback timer. Check the router before trying again."
            }
        } catch { self.error = error.localizedDescription }
    }

    private func formatRouterTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }

    private func loadTime() async {
        do { routerTime = try await client.routerLocalTime(token: token); timeError = nil }
        catch { timeError = error.localizedDescription }
    }

    private func syncTime() async {
        loading = true
        defer { loading = false }
        do {
            try await client.syncRouterTime(token: token, date: Date())
            await loadTime()
            notice = "Time synchronization requested."
        } catch { timeError = error.localizedDescription }
    }

    private func updatePassword() async {
        loading = true
        defer { loading = false }
        error = nil
        notice = nil
        do {
            let passwordToSave = newPassword
            try await client.setRouterPassword(token: token, username: username, password: passwordToSave)
            onPasswordChanged(passwordToSave)
            newPassword = ""
            confirmPassword = ""
            notice = "Password updated."
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func apply() async {
        guard let settings, validHostname else { return }
        loading = true
        defer { loading = false }
        error = nil
        notice = nil
        do {
            try await client.stageHostname(token: token, section: settings.section, hostname: hostname)
            // Start the local deadline before the request: the router's timer can start before the response arrives.
            let deadline = Date().addingTimeInterval(90)
            do {
                try await client.applyWithRollback(token: token, timeout: 90)
                rollbackDeadline = deadline
            } catch {
                self.error = "Could not verify whether the change was applied: \(error.localizedDescription). The change may still be staged, or it may have been applied with a rollback timer. Check the router before trying again."
            }
        } catch { self.error = error.localizedDescription }
    }

}
