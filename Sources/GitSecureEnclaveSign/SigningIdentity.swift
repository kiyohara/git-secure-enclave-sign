import CryptoKit
import Foundation
import LocalAuthentication
import Security

struct SigningIdentity {
    let publicKey: P384.Signing.PublicKey
    let label: String
    let signDER: (Data) throws -> Data

    static func matching(_ requested: Data, in identities: [Self]) throws -> Self {
        let matches = identities.filter { SSHSIG.publicKeyBlob($0.publicKey) == requested }
        guard matches.count == 1 else {
            throw CommandError("指定された公開鍵に一致する鍵は \(matches.count) 件です（1件必要）")
        }
        return matches[0]
    }

    static func tokenIdentities() throws -> [Self] {
        let context = LAContext()
        context.interactionNotAllowed = true
        let query: [CFString: Any] = [
            kSecClass: kSecClassIdentity,
            kSecAttrAccessGroup: kSecAttrAccessGroupToken,
            kSecUseAuthenticationContext: context,
            kSecReturnRef: true,
            kSecMatchLimit: kSecMatchLimitAll
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        try check(status, stage: "トークン identity の検索")
        guard let identities = result as? [SecIdentity] else {
            throw CommandError("トークン identity の検索結果を読み取れません")
        }
        return try identities.compactMap { identity in
            var certificate: SecCertificate?
            try check(SecIdentityCopyCertificate(identity, &certificate), stage: "トークン証明書の取得")
            guard let certificate, let key = SecCertificateCopyKey(certificate),
                  let attrs = SecKeyCopyAttributes(key) as? [CFString: Any],
                  attrs[kSecAttrKeyType] as? String == kSecAttrKeyTypeECSECPrimeRandom as String,
                  attrs[kSecAttrKeySizeInBits] as? Int == 384 else { return nil }
            guard let point = SecKeyCopyExternalRepresentation(key, nil) as Data? else {
                throw CommandError("証明書から P-384 公開鍵を取得できません")
            }
            let publicKey = try P384.Signing.PublicKey(x963Representation: point)
            let subject = SecCertificateCopySubjectSummary(certificate) as String? ?? ""
            let label = subject.components(separatedBy: .controlCharacters).joined(separator: " ")
            return Self(publicKey: publicKey, label: label) { message in
                try withExtendedLifetime(context) {
                    var privateKey: SecKey?
                    try check(SecIdentityCopyPrivateKey(identity, &privateKey), stage: "トークン秘密鍵参照の取得")
                    let algorithm = SecKeyAlgorithm.ecdsaSignatureMessageX962SHA384
                    guard let privateKey, SecKeyIsAlgorithmSupported(privateKey, .sign, algorithm) else {
                        throw CommandError("このトークン鍵では ECDSA/SHA-384 を利用できません")
                    }
                    var error: Unmanaged<CFError>?
                    guard let der = SecKeyCreateSignature(privateKey, algorithm, message as CFData, &error) else {
                        let reason = error?.takeRetainedValue().localizedDescription ?? "詳細不明"
                        throw CommandError("トークン鍵による署名失敗: \(reason)")
                    }
                    return der as Data
                }
            }
        }
    }

    private static func check(_ status: OSStatus, stage: String) throws {
        guard status == errSecSuccess else {
            let detail = SecCopyErrorMessageString(status, nil) as String? ?? "詳細不明"
            throw CommandError("\(stage): OSStatus \(status) (\(detail))")
        }
    }
}
