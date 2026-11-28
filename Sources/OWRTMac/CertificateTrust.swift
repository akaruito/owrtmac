import CryptoKit
import Foundation
import Security

struct CertificateWarning: Identifiable {
    let id = UUID()
    let host: String
    let port: Int
    let subject: String
    let fingerprint: String
}

enum CertificateDecision {
    case reject, connection, always
}

struct CertificateTrustStore {
    private let defaults: UserDefaults
    private let defaultsKey = "trustedRouterCertificates"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static func hostKey(address: String) -> String? {
        guard let components = URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.scheme?.lowercased() == "https", let host = components.host, !host.isEmpty else { return nil }
        return hostKey(host: host, port: components.port ?? 443)
    }

    static func hostKey(host: String, port: Int) -> String {
        let normalized = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return "\(normalized):\(port)"
    }

    func removeTrustIfUnshared(address: String, remaining: [Device]) {
        guard let key = Self.hostKey(address: address),
              !remaining.contains(where: { Self.hostKey(address: $0.address) == key }) else { return }
        var trusted = defaults.dictionary(forKey: defaultsKey) as? [String: String] ?? [:]
        guard trusted.removeValue(forKey: key) != nil else { return }
        defaults.set(trusted, forKey: defaultsKey)
    }
}

@MainActor
final class CertificateApprovalBroker {
    private let requestApproval: @MainActor @Sendable (CertificateWarning) async -> CertificateDecision
    private let defaults: UserDefaults
    private var accepted = Set<String>()
    private var pending: [String: Task<CertificateDecision, Never>] = [:]
    private var previous: Task<Void, Never>?
    private let defaultsKey = "trustedRouterCertificates"

    init(defaults: UserDefaults = .standard, requestApproval: @escaping @MainActor @Sendable (CertificateWarning) async -> CertificateDecision) {
        self.defaults = defaults
        self.requestApproval = requestApproval
    }

    func approve(_ warning: CertificateWarning) async -> Bool {
        let host = CertificateTrustStore.hostKey(host: warning.host, port: warning.port)
        let key = "\(host)|\(warning.fingerprint)"
        let saved = defaults.dictionary(forKey: defaultsKey) as? [String: String] ?? [:]
        if saved[host] == warning.fingerprint || accepted.contains(key) { return true }
        if let task = pending[key] { return await task.value != .reject }
        let prior = previous
        let task = Task { @MainActor in
            await prior?.value
            return await requestApproval(warning)
        }
        pending[key] = task
        previous = Task { _ = await task.value }
        let decision = await task.value
        pending[key] = nil
        if decision != .reject { accepted.insert(key) }
        if decision == .always {
            var trusted = defaults.dictionary(forKey: defaultsKey) as? [String: String] ?? [:]
            trusted[host] = warning.fingerprint
            defaults.set(trusted, forKey: defaultsKey)
        }
        return decision != .reject
    }
}

final class CertificateTrustDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let broker: CertificateApprovalBroker

    @MainActor init(requestApproval: @escaping @MainActor @Sendable (CertificateWarning) async -> CertificateDecision) {
        self.broker = CertificateApprovalBroker(requestApproval: requestApproval)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let original = task.originalRequest?.url, let target = request.url,
              original.scheme?.lowercased() == target.scheme?.lowercased(),
              original.host?.lowercased() == target.host?.lowercased(),
              (original.port ?? (original.scheme?.lowercased() == "https" ? 443 : 80)) == (target.port ?? (target.scheme?.lowercased() == "https" ? 443 : 80)) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        if SecTrustEvaluateWithError(trust, nil) {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        guard let certificates = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let certificate = certificates.first else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        let data = SecCertificateCopyData(certificate) as Data
        let fingerprint = SHA256.hash(data: data).map { String(format: "%02X", $0) }.joined(separator: ":")
        let warning = CertificateWarning(
            host: challenge.protectionSpace.host,
            port: challenge.protectionSpace.port,
            subject: SecCertificateCopySubjectSummary(certificate) as String? ?? "Unknown",
            fingerprint: fingerprint
        )
        let credential = URLCredential(trust: trust)
        Task { @MainActor in
            let approved = await broker.approve(warning)
            completionHandler(approved ? .useCredential : .cancelAuthenticationChallenge, approved ? credential : nil)
        }
    }
}
