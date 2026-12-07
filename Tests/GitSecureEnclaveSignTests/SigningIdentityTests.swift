import CryptoKit
import Foundation
import Testing
@testable import GitSecureEnclaveSign

@Test func selectsOnlyOneMatchingPublicKey() throws {
    func identity() -> SigningIdentity {
        let key = P384.Signing.PrivateKey()
        return SigningIdentity(publicKey: key.publicKey, label: "same label") { _ in
            Issue.record("選択時に署名が要求されました")
            return Data()
        }
    }
    let first = identity()
    let second = identity()
    let wanted = SSHSIG.publicKeyBlob(second.publicKey)
    let selected = try SigningIdentity.matching(wanted, in: [first, second])
    #expect(SSHSIG.publicKeyBlob(selected.publicKey) == wanted)
    #expect(throws: CommandError.self) { try SigningIdentity.matching(wanted, in: [first]) }
    #expect(throws: CommandError.self) { try SigningIdentity.matching(wanted, in: [second, first, second]) }
}
