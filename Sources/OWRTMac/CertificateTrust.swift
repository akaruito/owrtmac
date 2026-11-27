import CryptoKit
import Foundation
import Security

struct CertificateWarning: Identifiable {
    let id = UUID()
    let host: String
    let subject: String
    let fingerprint: String
}

final class CertificateTrustDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let requestApproval: @MainActor @Sendable (CertificateWarning) async -> Bool

    init(requestApproval: @escaping @MainActor @Sendable (CertificateWarning) async -> Bool) {
        self.requestApproval = requestApproval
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
            subject: SecCertificateCopySubjectSummary(certificate) as String? ?? "Unknown",
            fingerprint: fingerprint
        )
        let credential = URLCredential(trust: trust)
        Task { @MainActor in
            let approved = await requestApproval(warning)
            completionHandler(approved ? .useCredential : .cancelAuthenticationChallenge, approved ? credential : nil)
        }
    }
}
