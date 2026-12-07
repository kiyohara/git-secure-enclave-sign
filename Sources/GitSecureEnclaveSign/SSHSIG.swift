import CryptoKit
import Foundation

enum SSHSIG {
    static let keyType = "ecdsa-sha2-nistp384"
    private static let magic = Data("SSHSIG".utf8)

    private static func uint32(_ value: UInt32) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }

    private static func field(_ bytes: Data) -> Data {
        uint32(UInt32(bytes.count)) + bytes
    }

    private static func field(_ text: String) -> Data {
        field(Data(text.utf8))
    }

    static func publicKeyBlob(_ key: P384.Signing.PublicKey) -> Data {
        field(keyType) + field("nistp384") + field(key.x963Representation)
    }

    // RFC 4251 の正の mpint。上位ビットが立つ場合だけ符号用の 0 を残す。
    static func mpint(_ bytes: Data) -> Data {
        let magnitude = bytes.drop(while: { $0 == 0 })
        let prefix = (magnitude.first ?? 0) >= 0x80 ? Data([0]) : Data()
        return field(prefix + magnitude)
    }

    static func sign(
        message: Data, publicKey: P384.Signing.PublicKey,
        signDER: (Data) throws -> Data
    ) throws -> Data {
        let fields = field("git") + field(Data()) + field("sha512")
        let payload = magic + fields + field(Data(SHA512.hash(data: message)))
        let signature = try P384.Signing.ECDSASignature(derRepresentation: signDER(payload))
        // CryptoKit の P-384 rawRepresentation は 48 バイトずつの r || s。
        let raw = signature.rawRepresentation
        let pair = mpint(raw.prefix(48)) + mpint(raw.suffix(48))
        let blob = magic + uint32(1) + field(publicKeyBlob(publicKey))
            + fields + field(field(keyType) + field(pair))
        let body = blob.base64EncodedString(options: [.lineLength76Characters, .endLineWithLineFeed])
        return Data("-----BEGIN SSH SIGNATURE-----\n\(body)\n-----END SSH SIGNATURE-----\n".utf8)
    }
}
