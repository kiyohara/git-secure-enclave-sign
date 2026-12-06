// macOS の既存 CTK 鍵を使い、ランダムな試験メッセージへの署名と検証を行う。
// キーは生成しない。probe の引数は list に表示された SSH 公開鍵の指紋。
import Foundation
import Security
import CryptoKit
import LocalAuthentication

struct ProbeError: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

func check(_ status: OSStatus, _ stage: String) throws {
    guard status == errSecSuccess else {
        let reason = SecCopyErrorMessageString(status, nil) as String? ?? "詳細不明"
        throw ProbeError("\(stage): OSStatus \(status) (\(reason))")
    }
}

func field(_ data: Data) -> Data {
    var count = UInt32(data.count).bigEndian
    return withUnsafeBytes(of: &count) { Data($0) } + data
}

func run(_ arguments: [String]) throws {
    let list = arguments == ["list"]
    guard list || (arguments.count == 2 && arguments[0] == "probe" && arguments[1].hasPrefix("SHA256:")) else {
        throw ProbeError("使い方: ctk-p384-probe list または ctk-p384-probe probe SHA256:…")
    }

    let context = LAContext()
    context.interactionNotAllowed = true
    let query: [CFString: Any] = [
        kSecClass: kSecClassIdentity,
        kSecAttrAccessGroup: kSecAttrAccessGroupToken,
        kSecUseAuthenticationContext: context,
        kSecMatchLimit: kSecMatchLimitAll,
        kSecReturnRef: true
    ]
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    guard status != errSecItemNotFound else { throw ProbeError("利用できるトークン identity がありません") }
    try check(status, "identity の検索")
    guard let identities = result as? [SecIdentity] else { throw ProbeError("identity の取得に失敗しました") }

    var matches = [(SecIdentity, SecKey)]()
    var count = 0
    for identity in identities {
        var certificate: SecCertificate?
        guard SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess,
              let certificate, let pub = SecCertificateCopyKey(certificate),
              let attrs = SecKeyCopyAttributes(pub) as? [CFString: Any],
              attrs[kSecAttrKeyType] as? String == kSecAttrKeyTypeECSECPrimeRandom as String,
              attrs[kSecAttrKeySizeInBits] as? Int == 384,
              let point = SecKeyCopyExternalRepresentation(pub, nil) as Data?,
              point.count == 97, point.first == 4 else { continue }
        let sshKey = field(Data("ecdsa-sha2-nistp384".utf8)) + field(Data("nistp384".utf8)) + field(point)
        let fingerprint = "SHA256:" + Data(SHA256.hash(data: sshKey)).base64EncodedString()
            .trimmingCharacters(in: CharacterSet(charactersIn: "="))
        count += 1
        if list {
            print(fingerprint, SecCertificateCopySubjectSummary(certificate) as String? ?? "(名称なし)")
        } else if fingerprint == arguments[1] {
            matches.append((identity, pub))
        }
    }
    if list {
        guard count > 0 else { throw ProbeError("P-384 のトークン identity が見つかりません") }
        return
    }
    guard matches.count == 1 else { throw ProbeError("指紋に一致した identity は \(matches.count) 件です") }
    let (identity, pub) = matches[0]
    var key: SecKey?
    try check(SecIdentityCopyPrivateKey(identity, &key), "秘密鍵参照の取得")
    let algorithm = SecKeyAlgorithm.ecdsaSignatureMessageX962SHA384
    guard let key, SecKeyIsAlgorithmSupported(key, .sign, algorithm) else {
        throw ProbeError("この鍵では ECDSA/SHA-384 を利用できません")
    }
    let message = Data(("ctk-p384-probe/" + UUID().uuidString).utf8)
    var error: Unmanaged<CFError>?
    guard let signature = SecKeyCreateSignature(key, algorithm, message as CFData, &error) else {
        throw ProbeError("署名失敗: \(String(describing: error?.takeRetainedValue()))")
    }
    guard SecKeyVerifySignature(pub, algorithm, message as CFData, signature, &error) else {
        throw ProbeError("署名検証失敗: \(String(describing: error?.takeRetainedValue()))")
    }
    print("署名・検証成功", ISO8601DateFormatter().string(from: Date()), arguments[1])
}

do {
    try run(Array(CommandLine.arguments.dropFirst()))
} catch {
    FileHandle.standardError.write(Data(("エラー: \(error)\n").utf8))
    exit(1)
}
