import Testing
@testable import GitSecureEnclaveSign

@Test func explicitHelpIsAvailable() {
    #expect(CLI.help(for: ["--help"])?.contains("git-secure-enclave-sign") == true)
    #expect(CLI.help(for: ["-h"]) == CLI.help(for: ["--help"]))
}

@Test func signingRequestsDoNotReturnHelpAsASignature() {
    #expect(CLI.help(for: []) == nil)
    #expect(CLI.help(for: ["-Y", "sign", "-n", "git", "-f", "test.pub", "commit"]) == nil)
}
