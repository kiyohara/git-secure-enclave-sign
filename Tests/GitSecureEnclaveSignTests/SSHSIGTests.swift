import Foundation
import Testing
@testable import GitSecureEnclaveSign

@Test func mpintUsesMinimalSignedEncoding() {
    #expect(SSHSIG.mpint(Data([0, 0])) == Data([0, 0, 0, 0]))
    #expect(SSHSIG.mpint(Data([0, 0x7f])) == Data([0, 0, 0, 1, 0x7f]))
    #expect(SSHSIG.mpint(Data([0, 0x80])) == Data([0, 0, 0, 2, 0, 0x80]))
}
