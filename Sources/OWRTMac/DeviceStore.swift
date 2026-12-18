import Foundation
import Security

struct Device: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var address: String
    var username: String
    var sshUsername: String?
    var sshPort: String?
}

struct DeviceStore {
    private let defaultsKey = "savedDevices"
    private let service = "com.owrtmac.router-credentials"

    func load() throws -> [Device] {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey) else { return [] }
        return try JSONDecoder().decode([Device].self, from: data)
    }

    func save(_ devices: [Device]) throws {
        let data = try JSONEncoder().encode(devices)
        UserDefaults.standard.set(data, forKey: defaultsKey)
    }

    func password(for id: UUID) throws -> String? {
        var query = keychainQuery(id)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        guard let data = result as? Data, let password = String(data: data, encoding: .utf8) else {
            throw KeychainError(status: errSecDecode)
        }
        return password
    }

    func savePassword(_ password: String, for id: UUID) throws {
        let query = keychainQuery(id)
        let data = Data(password.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
        } else if status != errSecSuccess {
            throw KeychainError(status: status)
        }
    }

    func deletePassword(for id: UUID) throws {
        let status = SecItemDelete(keychainQuery(id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }

    private func keychainQuery(_ id: UUID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: id.uuidString]
    }
}

private struct KeychainError: LocalizedError {
    let status: OSStatus
    var errorDescription: String? {
        (SecCopyErrorMessageString(status, nil) as String?) ?? "Keychain error (\(status))."
    }
}
