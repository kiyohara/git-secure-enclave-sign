// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "git-secure-enclave-sign",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "git-secure-enclave-sign", targets: ["GitSecureEnclaveSign"])
    ],
    targets: [
        .executableTarget(name: "GitSecureEnclaveSign"),
        .testTarget(name: "GitSecureEnclaveSignTests", dependencies: ["GitSecureEnclaveSign"])
    ]
)
