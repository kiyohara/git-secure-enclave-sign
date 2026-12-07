import Testing
@testable import GitSecureEnclaveSign

private func gitOptions(for operation: VerificationOperation) -> [String] {
    switch operation {
    case .findPrincipals: ["-f", "allowed signers", "-s", "signature"]
    case .verify: ["-n", "git", "-f", "allowed signers", "-I", "signer", "-s", "signature"]
    case .checkNoValidate: ["-n", "git", "-s", "signature"]
    }
}

@Test(arguments: VerificationOperation.allCases)
func acceptsGitVerificationArguments(_ operation: VerificationOperation) throws {
    let options = gitOptions(for: operation)
    let expected = ["-Y", operation.rawValue] + options
    #expect(try operation.arguments(for: options[...]) == expected)
    #expect(try operation.arguments(for: (options + [""])[...]) == expected)

    let time = "verify-time=20261207161147"
    for timeOptions in [["-O" + time], ["-O", time]] {
        let args = options + timeOptions
        #expect(try operation.arguments(for: args[...]) == expected + ["-O", time])
    }
}

@Test(arguments: VerificationOperation.allCases)
func rejectsAdditionalOperationBeforeDelegation(_ operation: VerificationOperation) {
    let options = gitOptions(for: operation)
    for duplicate in [["-Y", operation.rawValue], ["-Y" + operation.rawValue]] {
        for args in [duplicate + options, options + duplicate] {
            #expect(throws: CommandError.self) { try operation.arguments(for: args[...]) }
        }
    }
}

@Test func revocationFileIsOnlyAllowedForVerify() throws {
    let revocation = ["-r", "revocation file"]
    for operation in VerificationOperation.allCases {
        let options = gitOptions(for: operation)
        let args = options + [""] + revocation
        if operation == .verify {
            #expect(try operation.arguments(for: args[...]) == ["-Y", "verify"] + options + revocation)
        } else {
            #expect(throws: CommandError.self) { try operation.arguments(for: args[...]) }
        }
    }
}

@Test func rejectsInvalidVerificationOptions() {
    let cases: [(VerificationOperation, [String])] = [
        (.findPrincipals, gitOptions(for: .findPrincipals) + ["-n", "git"]),
        (.checkNoValidate, gitOptions(for: .checkNoValidate) + ["-f", "allowed"]),
        (.verify, gitOptions(for: .verify) + ["-s", "second signature"]),
        (.verify, gitOptions(for: .verify) + ["unexpected"]),
        (.verify, gitOptions(for: .verify) + ["-O", "other=value"]),
        (.verify, gitOptions(for: .verify) + ["-Overify-time="]),
        (.verify, gitOptions(for: .verify) + ["-r"]),
        (.verify, ["-n", "git", "-s", "signature"]),
        (.checkNoValidate, ["-n", "other", "-s", "signature"])
    ]
    for (operation, args) in cases {
        #expect(throws: CommandError.self) { try operation.arguments(for: args[...]) }
    }
}
