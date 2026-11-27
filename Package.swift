// swift-tools-version: 6.0
import PackageDescription
import Foundation

var targets: [Target] = [.executableTarget(name: "OWRTMac", dependencies: [.product(name: "SwiftTerm", package: "SwiftTerm")])]
let packageDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
if FileManager.default.fileExists(atPath: packageDirectory.appendingPathComponent("Tests/OWRTMacTests").path) {
    targets.append(.testTarget(name: "OWRTMacTests", dependencies: ["OWRTMac"]))
}

let package = Package(
    name: "OWRTMac",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "OWRTMac", targets: ["OWRTMac"])],
    dependencies: [.package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.19.0")],
    targets: targets
)
