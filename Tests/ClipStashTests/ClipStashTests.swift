import Foundation
import Testing
@testable import ClipStash

@Suite struct TransformTests {
    @Test func cleanLinkRemovesTrackingOnly() {
        let link = "https://example.com/page?id=7&utm_source=news&utm_medium=email&fbclid=abc"
        #expect(PasteTransform.cleanLink.apply(link) == "https://example.com/page?id=7")
        #expect(PasteTransform.cleanLink.apply("https://youtu.be/xyz?si=AbC123") == "https://youtu.be/xyz")
        #expect(PasteTransform.cleanLink.apply("https://example.com/?q=swift") == nil) // nothing to remove
        #expect(PasteTransform.cleanLink.apply("not a link ?utm_source=x") == nil)
    }

    @Test func trimmedAndCase() {
        #expect(PasteTransform.trimmed.apply("  hello \n\n") == "hello")
        #expect(PasteTransform.trimmed.apply("hello") == nil)
        #expect(PasteTransform.uppercase.apply("abc") == "ABC")
        #expect(PasteTransform.titleCase.apply("hello world") == "Hello World")
    }

    @Test func json() {
        #expect(PasteTransform.compactJSON.apply("{\n  \"b\": 1,\n  \"a\": [1, 2]\n}") == #"{"a":[1,2],"b":1}"#)
        #expect(PasteTransform.prettyJSON.apply(#"{"a":1}"#)?.contains("\n") == true)
        #expect(PasteTransform.prettyJSON.apply("plain words") == nil)
        #expect(PasteTransform.prettyJSON.apply("42") == nil) // a bare number isn't worth reformatting
    }
}

@Suite struct SecretTests {
    @Test(arguments: [
        "sk-proj-abcdefghijklmnopqrstuvwxyz012345",
        "ghp_aBcDeFgHiJkLmNoPqRsTuVwXyZ0123456789",
        "xoxb-1234567890-0987654321-AbCdEfGhIjKlMnOp",
        "AKIAIOSFODNN7EXAMPLE",
        "AIzaSyA1234567890abcdefghijklmnopqrstuv",
        "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U",
        "-----BEGIN OPENSSH PRIVATE KEY-----\nb3BlbnNzaC1rZXktdjEAAAAA\n-----END OPENSSH PRIVATE KEY-----",
        "482915",
        "4111 1111 1111 1111",
        "5555-5555-5555-4444",
    ])
    func flagsSecrets(_ value: String) {
        #expect(Secrets.looksSecret(value))
    }

    @Test(arguments: [
        "2026", "75001", "1234", "+1 415 555 0132", "Order #48291", "hello world",
        "https://github.com/apple/swift", "4111 1111 1111 1112", // fails the Luhn check
        "1234567890123456", // 16 digits starting with 1: not a card network
        "ghp_short", "sk-", "a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0", // a commit hash
        "2026-10-16", "192.168.1.10", "eyJ.not.ajwt",
    ])
    func ignoresOrdinaryText(_ value: String) {
        #expect(!Secrets.looksSecret(value))
    }
}

@Suite struct HistoryFormatTests {
    /// A history.json written by 1.3, before `name`, `expiresAt` and `ocrText` existed, must still load.
    @Test func decodesHistoryFromBefore1_4() throws {
        let json = """
        [{"id":"6B1E2C1A-3F7D-4C55-9E2B-1C8E4F0A9D21","kind":"text","text":"hello","date":782000000,
          "pinned":true,"hash":"text:abc","sourceName":"Notes","sourceBundleID":"com.apple.Notes"}]
        """
        let items = try JSONDecoder().decode([ClipItem].self, from: Data(json.utf8))
        #expect(items.count == 1)
        #expect(items[0].pinned && items[0].name == nil && items[0].expiresAt == nil && items[0].ocrText == nil)
    }

    @Test func roundTripsNewFields() throws {
        var item = ClipItem(kind: .image, hash: "image:1")
        item.name = "Receipt"
        item.ocrText = "Total 12.50"
        item.expiresAt = Date(timeIntervalSince1970: 1_000)
        let decoded = try JSONDecoder().decode([ClipItem].self, from: JSONEncoder().encode([item]))
        #expect(decoded == [item])
    }
}

@Suite struct SearchTests {
    @Test func matchesNameTextAndImageText() {
        var item = ClipItem(kind: .text, text: "221B Baker Street", hash: "t")
        item.name = "Home address"
        #expect(searchMatches(item, "home baker"))
        #expect(searchMatches(item, "BAKER")) // ignores case
        #expect(!searchMatches(item, "office"))

        var image = ClipItem(kind: .image, hash: "i")
        image.ocrText = "Error: Café not found"
        #expect(searchMatches(image, "cafe error")) // ignores accents
    }

    @Test func secretsAreNotFoundByTheirContent() {
        var secret = ClipItem(kind: .text, text: "ghp_aBcDeFgHiJkLmNoPqRsTuVwXyZ0123456789", hash: "s")
        secret.expiresAt = .distantFuture
        #expect(!searchMatches(secret, "ghp_aBcD"))
        #expect(secret.rowTitle == "•••••••• Secret")
    }

    @Test func rowTitleCollapsesLines() {
        let item = ClipItem(kind: .text, text: "first\n\nsecond", hash: "r")
        #expect(item.rowTitle == "first ⏎ second")
        let code = ClipItem(kind: .text, text: "BEGIN;\n    UPDATE roles\t\tSET  x", hash: "c")
        #expect(code.rowTitle == "BEGIN; ⏎ UPDATE roles SET x")
    }
}

@Suite struct ListPresentationTests {
    @Test @MainActor func groupsByDateKeepingOrder() {
        let now = Date()
        let day: TimeInterval = 86_400
        let items = [0, 1, 3, 20, 90].map { days in
            ClipItem(kind: .text, text: "\(days)", date: now.addingTimeInterval(-Double(days) * day), hash: "\(days)")
        }
        let sections = LibraryView.dateSections(items, now: now)
        #expect(sections.map(\.title) == ["Today", "Yesterday", "Previous 7 Days", "Previous 30 Days", "Older"])
        #expect(sections.flatMap(\.items) == items)
    }

    @Test func linkTitlesDropTheScheme() {
        let link = ClipItem(kind: .link, text: "https://www.github.com/apple/swift", hash: "l")
        #expect(link.rowTitle == "github.com/apple/swift")
    }
}
