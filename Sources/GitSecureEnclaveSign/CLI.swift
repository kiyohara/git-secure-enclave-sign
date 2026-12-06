import Darwin
import Foundation

@main
enum CLI {
    static func help(for arguments: [String]) -> String? {
        guard arguments == ["--help"] || arguments == ["-h"] else { return nil }
        return """
        git-secure-enclave-sign — SSH commit signing with the macOS Secure Enclave
        Usage: git-secure-enclave-sign --help

        Development scaffold. Commit signing is not implemented yet.
        """
    }

    static func main() {
        if let message = help(for: Array(CommandLine.arguments.dropFirst())) {
            print(message)
            return
        }
        FileHandle.standardError.write(Data("署名機能は開発中です。使い方は --help で確認できます。\n".utf8))
        exit(EXIT_FAILURE)
    }
}
