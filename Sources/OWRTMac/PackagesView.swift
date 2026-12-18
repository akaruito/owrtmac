import SwiftUI

struct PackagesView: View {
    let client: RPCClient
    let token: String
    let hasPendingChange: Bool
    @State private var packages: [InstalledPackage] = []
    @State private var availablePackages: [InstalledPackage]?
    @State private var upgradablePackages: [UpgradablePackage]?
    @State private var display: PackageDisplay = .installed
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    @State private var query = ""
    @State private var packageName = ""
    @State private var backend: PackageBackend?
    @State private var pending: PendingPackageAction?
    @State private var notice: String?

    private struct PendingPackageAction: Identifiable {
        let action: PackageAction
        let name: String
        var id: String { "\(action.rawValue):\(name)" }
    }

    private enum PackageDisplay: String, CaseIterable {
        case installed = "Installed"
        case available = "Available"
        case upgradable = "Upgradable"
    }

    private var displayed: [InstalledPackage] {
        display == .installed ? packages : availablePackages ?? []
    }

    private var filtered: [InstalledPackage] {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return displayed.filter { value.isEmpty || $0.name.localizedCaseInsensitiveContains(value) || $0.version.localizedCaseInsensitiveContains(value) }
    }

    private var filteredUpgradable: [UpgradablePackage] {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return (upgradablePackages ?? []).filter {
            value.isEmpty || $0.name.localizedCaseInsensitiveContains(value) ||
            $0.currentVersion.localizedCaseInsensitiveContains(value) ||
            $0.newVersion.localizedCaseInsensitiveContains(value)
        }
    }

    var body: some View {
        let installedNames = Set(packages.map(\.name))
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Software").font(.largeTitle.bold())
                    Text("Manage packages available to the router.").foregroundStyle(.secondary)
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await refresh() } }.disabled(loading)
                Button("Update Lists…") { pending = PendingPackageAction(action: .update, name: "") }
                    .disabled(loading || backend?.executable == nil || hasPendingChange)
            }
            Picker("Packages", selection: $display) {
                ForEach(PackageDisplay.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
            }.pickerStyle(.segmented).disabled(loading)
            TextField("Search packages", text: $query).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Package name", text: $packageName).textFieldStyle(.roundedBorder)
                Button("Install…") {
                    pending = PendingPackageAction(action: .install, name: packageName.trimmingCharacters(in: .whitespacesAndNewlines))
                }.disabled(loading || backend?.executable == nil || packageName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || hasPendingChange)
            }
            if loaded && backend?.executable == nil {
                Text("Package installation and removal are unavailable with this router's current package interface.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if hasPendingChange {
                Text("Confirm or revert the pending configuration change before managing packages.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if let notice { Text(notice).foregroundStyle(.secondary).textSelection(.enabled) }
            if display == .upgradable {
                if let upgradablePackages {
                    Text("\(filteredUpgradable.count) of \(upgradablePackages.count) upgradable packages")
                        .font(.caption).foregroundStyle(.secondary)
                    if filteredUpgradable.isEmpty {
                        Text(upgradablePackages.isEmpty ? "All packages are up to date." : "No matching upgradable packages.")
                            .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(24)
                    }
                    LazyVStack(spacing: 0) {
                        ForEach(filteredUpgradable) { package in
                            HStack {
                                Text(package.name).textSelection(.enabled)
                                Spacer()
                                Text("\(package.currentVersion) → \(package.newVersion)")
                                    .foregroundStyle(.secondary).textSelection(.enabled)
                                if backend == .packageManager {
                                    Button("Upgrade…") {
                                        pending = PendingPackageAction(action: .upgrade, name: package.name)
                                    }.disabled(loading || hasPendingChange)
                                }
                            }
                            .padding(.vertical, 8)
                            Divider()
                        }
                    }
                }
            } else {
            if display == .installed ? loaded : availablePackages != nil {
                Text("\(filtered.count) of \(displayed.count) packages").font(.caption).foregroundStyle(.secondary)
                if filtered.isEmpty {
                    Text(displayed.isEmpty ? (display == .installed ? "No installed packages reported." : "No available packages reported. Package lists may need updating on the router.") : "No matching packages.")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(24)
                }
            }
            LazyVStack(spacing: 0) {
                ForEach(filtered) { package in
                    HStack {
                        Text(package.name).textSelection(.enabled)
                        Spacer()
                        Text(package.version).foregroundStyle(.secondary).textSelection(.enabled)
                        if display == .installed {
                            if backend == .packageManager {
                                Button("Upgrade…") { pending = PendingPackageAction(action: .upgrade, name: package.name) }
                                    .disabled(loading || hasPendingChange)
                            }
                            Button("Remove…") { pending = PendingPackageAction(action: .remove, name: package.name) }
                                .disabled(loading || backend?.executable == nil || hasPendingChange)
                        } else if installedNames.contains(package.name) {
                            Text("Installed").foregroundStyle(.secondary)
                        } else {
                            Button("Install…") { pending = PendingPackageAction(action: .install, name: package.name) }
                                .disabled(loading || backend?.executable == nil || hasPendingChange)
                        }
                    }
                    .padding(.vertical, 8)
                    Divider()
                }
            }
            }
        }
        .task { await load() }
        .onChange(of: display) { value in
            if value == .available && availablePackages == nil { Task { await loadAvailable() } }
            if value == .upgradable && upgradablePackages == nil { Task { await loadUpgradable() } }
        }
        .alert(item: $pending) { operation in
            let verb = operation.action == .install ? "Install" : operation.action == .remove ? "Remove" : operation.action == .upgrade ? "Upgrade" : "Update"
            let title = operation.action == .update ? "Update package lists?" : "\(verb) \(operation.name)?"
            let message = operation.action == .update ? "The router will download package indexes from its configured repositories." : "Package changes take effect immediately and cannot be rolled back automatically. The router chooses the package version and may change dependencies. Package changes can affect services or connectivity."
            return Alert(title: Text(title), message: Text(message),
                         primaryButton: operation.action == .remove ? .destructive(Text(verb)) { Task { await run(operation) } } : .default(Text(verb)) { Task { await run(operation) } },
                         secondaryButton: .cancel())
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let inventory = try await client.packageInventory(token: token)
            packages = inventory.packages; backend = inventory.backend; loaded = true; error = nil
        }
        catch { self.error = error.localizedDescription }
    }

    private func refresh() async {
        await load()
        if display == .available { await loadAvailable() }
        if display == .upgradable { await loadUpgradable() }
    }

    private func loadUpgradable() async {
        guard let backend else { return }
        loading = true
        defer { loading = false }
        do {
            upgradablePackages = try await client.upgradablePackages(token: token, backend: backend)
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func loadAvailable() async {
        guard let backend else { return }
        loading = true
        defer { loading = false }
        do {
            availablePackages = try await client.availablePackages(token: token, backend: backend)
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func run(_ operation: PendingPackageAction) async {
        guard let backend else { return }
        loading = true
        notice = nil
        error = nil
        defer { loading = false }
        let result: PackageActionResult
        do {
            result = try await client.runPackageAction(token: token, backend: backend, action: operation.action, name: operation.name)
        } catch {
            self.error = "Could not verify the package action: \(error.localizedDescription). Refresh the package list before trying again."
            return
        }
        let output = [result.stdout, result.stderr].filter { !$0.isEmpty }.joined(separator: "\n")
        if result.code != 0 {
            error = "Package action failed (exit code \(result.code)).\(output.isEmpty ? "" : "\n" + output)"
            return
        }
        if operation.action == .install { packageName = "" }
        do {
            let inventory = try await client.packageInventory(token: token)
            packages = inventory.packages; self.backend = inventory.backend; loaded = true
            if operation.action == .update && availablePackages != nil {
                availablePackages = try await client.availablePackages(token: token, backend: inventory.backend)
            }
            notice = output.isEmpty ? (operation.action == .update ? "Package lists updated." : "Package action completed.") : output
        } catch {
            self.error = "The package action completed, but the list could not be refreshed: \(error.localizedDescription)"
        }
    }
}
