import Foundation

/// "Paste as…" conversions for text clips.
enum PasteTransform: String, CaseIterable, Identifiable {
    case trimmed, cleanLink, uppercase, lowercase, titleCase, prettyJSON, compactJSON

    var id: String { rawValue }

    var title: String {
        switch self {
        case .trimmed: return String(localized: "Trimmed")
        case .cleanLink: return String(localized: "Link Without Tracking")
        case .uppercase: return String(localized: "UPPERCASE")
        case .lowercase: return String(localized: "lowercase")
        case .titleCase: return String(localized: "Title Case")
        case .prettyJSON: return String(localized: "Pretty JSON")
        case .compactJSON: return String(localized: "One-Line JSON")
        }
    }

    /// The converted text, or nil when this conversion doesn't apply or wouldn't change anything
    /// (so menus can leave it out).
    func apply(_ text: String) -> String? {
        let result: String?
        switch self {
        case .trimmed: result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        case .cleanLink: result = Self.cleanLink(text)
        case .uppercase: result = text.uppercased()
        case .lowercase: result = text.lowercased()
        case .titleCase: result = text.capitalized
        case .prettyJSON: result = Self.json(text, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        case .compactJSON: result = Self.json(text, options: [.sortedKeys, .withoutEscapingSlashes])
        }
        guard let result, !result.isEmpty, result != text else { return nil }
        return result
    }

    /// Query parameters that only track where a click came from.
    private static let trackingParameters: Set<String> = [
        "fbclid", "gclid", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "twclid", "igshid", "igsh",
        "mc_cid", "mc_eid", "_hsenc", "_hsmi", "mkt_tok", "ref_src", "si", "spm",
    ]

    private static func cleanLink(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace), var components = URLComponents(string: trimmed),
              components.scheme?.hasPrefix("http") == true, let query = components.queryItems, !query.isEmpty else { return nil }
        let kept = query.filter { item in
            let name = item.name.lowercased()
            return !name.hasPrefix("utm_") && !trackingParameters.contains(name)
        }
        guard kept.count < query.count else { return nil }
        components.queryItems = kept.isEmpty ? nil : kept
        return components.string
    }

    // shortcut: JSONSerialization doesn't keep key order, so keys come out sorted; use a hand-written formatter if people mind.
    private static func json(_ text: String, options: JSONSerialization.WritingOptions) -> String? {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              object is [Any] || object is [String: Any],
              let output = try? JSONSerialization.data(withJSONObject: object, options: options) else { return nil }
        return String(data: output, encoding: .utf8)
    }
}

/// Spots copied secrets that apps didn't mark as concealed: API keys, one-time codes, card numbers.
/// Tuned to avoid false alarms, because a flagged clip deletes itself.
enum Secrets {
    private static let keyPrefixes = [
        "sk-", "sk_live_", "sk_test_", "rk_live_", "ghp_", "gho_", "ghu_", "ghs_", "ghr_", "github_pat_",
        "glpat-", "xoxb-", "xoxp-", "xoxa-", "xoxs-", "npm_", "pypi-", "hf_", "dop_v1_", "shpat_", "sq0atp-",
    ]

    static func looksSecret(_ text: String) -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.count <= 20_000 else { return false }
        if value.contains("-----BEGIN"), value.contains("PRIVATE KEY-----") { return true }
        if isCardNumber(value) { return true }
        guard !value.contains(where: \.isWhitespace) else { return false }

        // One-time codes: 6 to 8 digits. Shorter numbers are too often years, PINs or postcodes.
        if (6...8).contains(value.count), value.allSatisfy(\.isASCIIDigit) { return true }
        if value.count >= 20, keyPrefixes.contains(where: value.hasPrefix) { return true }
        // AWS access key IDs and Google API keys have fixed shapes.
        if value.count == 20, value.hasPrefix("AKIA") || value.hasPrefix("ASIA"),
           value.allSatisfy({ $0.isASCIIDigit || ("A"..."Z").contains($0) }) { return true }
        if value.count == 39, value.hasPrefix("AIza") { return true }
        // JSON Web Tokens: three base64url parts, the first one starting with `{"`.
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        if value.count >= 30, value.hasPrefix("eyJ"), parts.count == 3, parts.allSatisfy({ !$0.isEmpty }) { return true }
        return false
    }

    /// 13 to 19 digits (spaces or dashes allowed), a card network's first digit, and a valid Luhn checksum.
    static func isCardNumber(_ value: String) -> Bool {
        guard value.allSatisfy({ $0.isASCIIDigit || $0 == " " || $0 == "-" }) else { return false }
        let digits = value.compactMap(\.wholeNumberValue)
        guard (13...19).contains(digits.count), let first = digits.first, (2...6).contains(first) else { return false }
        let sum = digits.reversed().enumerated().reduce(0) { sum, pair in
            let (index, digit) = pair
            guard index % 2 == 1 else { return sum + digit }
            let doubled = digit * 2
            return sum + (doubled > 9 ? doubled - 9 : doubled)
        }
        return sum % 10 == 0
    }
}

private extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
