enum VerificationOperation: String, CaseIterable {
    case findPrincipals = "find-principals"
    case verify
    case checkNoValidate = "check-novalidate"

    private var requiredOptions: Set<String> {
        switch self {
        case .findPrincipals: ["-f", "-s"]
        case .verify: ["-n", "-f", "-I", "-s"]
        case .checkNoValidate: ["-n", "-s"]
        }
    }

    func arguments(for input: ArraySlice<String>) throws -> [String] {
        var remaining = requiredOptions
        remaining.insert("-O")
        if self == .verify { remaining.insert("-r") }
        var args = input
        var command = ["-Y", rawValue]
        var previousOption: String?

        while let token = args.popFirst() {
            // Git passes an empty verify-time argument after -s when the timestamp is absent.
            if token.isEmpty, previousOption == "-s" {
                guard remaining.remove("-O") != nil else {
                    throw CommandError("検証時刻が重複しています")
                }
                previousOption = "-O"
                continue
            }
            let attachedTime = token.hasPrefix("-Overify-time=")
            let option = attachedTime ? "-O" : token
            guard remaining.remove(option) != nil else {
                throw CommandError("\(rawValue) で未対応または重複した引数です: \(token)")
            }
            let value = attachedTime ? String(token.dropFirst(2)) : args.popFirst()
            guard let value, !value.isEmpty else { throw CommandError("\(option) の値が必要です") }
            if option == "-n", value != "git" {
                throw CommandError("検証には git 名前空間を指定してください")
            }
            if option == "-O", !(value.hasPrefix("verify-time=") && value.count > "verify-time=".count) {
                throw CommandError("検証オプションには verify-time を指定してください")
            }
            command.append(contentsOf: [option, value])
            previousOption = option
        }

        let missing = remaining.intersection(requiredOptions)
        guard missing.isEmpty else {
            throw CommandError("\(rawValue) に必要な引数がありません: \(missing.sorted().joined(separator: ", "))")
        }
        return command
    }
}
