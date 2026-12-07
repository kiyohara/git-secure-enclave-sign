import CryptoKit
import Darwin
import Foundation

struct CommandError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

@main
enum CLI {
    static func help(for arguments: [String]) -> String? {
        guard arguments == ["--help"] || arguments == ["-h"] else { return nil }
        return """
        git-secure-enclave-sign — Git の SSH コミット署名
        検証用: git-secure-enclave-sign --test-software-key <PKCS#8 PEM> -Y sign -n git -f <公開鍵> [-U] <ファイル>
        Git の検証要求は /usr/bin/ssh-keygen に委譲します。CTK 鍵との接続は開発中です。
        """
    }

    static func run(_ arguments: [String]) throws {
        if let message = help(for: arguments) {
            print(message)
            return
        }
        var args = arguments[...]
        var testKeyPath: String?
        if args.first == "--test-software-key" {
            args = args.dropFirst()
            guard let path = args.popFirst() else { throw CommandError("検証用 PEM 鍵を指定してください") }
            testKeyPath = path
        }

        guard args.popFirst() == "-Y", let operation = args.popFirst() else {
            throw CommandError("使い方は --help で確認できます")
        }
        switch operation {
        case "find-principals", "verify", "check-novalidate":
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
            process.arguments = ["-Y", operation] + args
            try process.run()
            process.waitUntilExit()
            exit(process.terminationStatus)
        case "sign":
            guard let testKeyPath else { throw CommandError("CTK 鍵での署名は未実装です") }
            guard args.popFirst() == "-n", args.popFirst() == "git" else {
                throw CommandError("署名には git 名前空間を指定してください")
            }
            guard args.popFirst() == "-f", let publicKeyPath = args.popFirst() else {
                throw CommandError("署名する公開鍵を指定してください")
            }
            if args.first == "-U" { args = args.dropFirst() }
            guard args.count == 1, let inputPath = args.first else {
                throw CommandError("署名する入力ファイルを指定してください")
            }
            try signTestMessage(privateKeyPath: testKeyPath, publicKeyPath: publicKeyPath, inputPath: inputPath)
        default:
            throw CommandError("未対応の操作です: \(operation)")
        }
    }

    private static func signTestMessage(privateKeyPath: String, publicKeyPath: String, inputPath: String) throws {
        let pem = try String(contentsOfFile: privateKeyPath, encoding: .utf8)
        let privateKey = try P384.Signing.PrivateKey(pemRepresentation: pem)
        let publicKey = try String(contentsOfFile: publicKeyPath, encoding: .utf8)
        let lines = publicKey.split(whereSeparator: \.isNewline)
        let columns = lines.first?.split(whereSeparator: \.isWhitespace) ?? []
        guard lines.count == 1, columns.count >= 2, columns[0] == SSHSIG.keyType,
              Data(base64Encoded: String(columns[1])) == SSHSIG.publicKeyBlob(privateKey.publicKey) else {
            throw CommandError("指定された公開鍵が検証用 P-384 鍵と一致しません")
        }
        let input = try Data(contentsOf: URL(fileURLWithPath: inputPath))
        let signature = try SSHSIG.sign(message: input, publicKey: privateKey.publicKey) { payload in
            try privateKey.signature(for: payload).derRepresentation
        }
        try signature.write(to: URL(fileURLWithPath: inputPath + ".sig"), options: .withoutOverwriting)
    }

    static func main() {
        do {
            try run(Array(CommandLine.arguments.dropFirst()))
        } catch {
            FileHandle.standardError.write(Data("署名コマンドのエラー: \(error.localizedDescription)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }
}
