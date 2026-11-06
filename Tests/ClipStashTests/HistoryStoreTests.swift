import AppKit
import CryptoKit
import Foundation
import Testing
@testable import ClipStash

/// Each test gets its own folder and its own pasteboard, so the real history and clipboard are never touched.
@MainActor
struct HistoryStoreTests {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ClipStashTests-\(UUID().uuidString)")
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("ClipStashTests-\(UUID().uuidString)"))

    func makeStore() -> HistoryStore { HistoryStore(directory: directory, pasteboard: pasteboard, polls: false) }

    func copy(_ string: String, extraTypes: [String] = []) {
        pasteboard.declareTypes([.string] + extraTypes.map { NSPasteboard.PasteboardType($0) }, owner: nil)
        pasteboard.setString(string, forType: .string)
    }

    @Test func capturesTextAndLinks() {
        let store = makeStore()
        copy("hello")
        store.poll()
        copy("https://example.com/page")
        store.poll()
        #expect(store.items.map(\.kind) == [.link, .text])
        #expect(store.items.map(\.text) == ["https://example.com/page", "hello"])
    }

    @Test func copyingAgainMovesToTopWithoutDuplicating() {
        let store = makeStore()
        for text in ["a", "b", "a"] { copy(text); store.poll() }
        #expect(store.items.map(\.text) == ["a", "b"])
    }

    @Test func sameTextWithDifferentSpacingIsOneClipWithTheNewestText() {
        let store = makeStore()
        copy("BEGIN;\n  UPDATE roles\n  SET x = 1;"); store.poll()
        store.togglePin(store.items[0])
        store.rename(store.items[0], to: "Roles query")
        copy("other"); store.poll()
        copy("BEGIN; UPDATE roles SET x = 1;"); store.poll()
        #expect(store.items.count == 2)
        #expect(store.items[0].text == "BEGIN; UPDATE roles SET x = 1;") // the version copied last, exactly
        #expect(store.items[0].pinned && store.items[0].name == "Roles query")
        copy("BEGIN; UPDATE roles SET x = 2;"); store.poll() // different words: a new clip
        #expect(store.items.count == 3)
    }

    /// Clips saved before 1.4 were hashed on their exact text; copying one again must still match it.
    @Test func exactRepeatOfAnOlderClipStillMatches() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let text = "line one\nline two"
        let oldHash = "text:" + SHA256Hex(text)
        let old = ClipItem(kind: .text, text: text, hash: oldHash)
        try JSONEncoder().encode([old]).write(to: directory.appendingPathComponent("history.json"))
        let store = makeStore()
        copy(text); store.poll()
        #expect(store.items.count == 1)
        #expect(store.items[0].id == old.id)
    }

    @Test func filteredResultsFollowQueryFilterAndHistoryChanges() {
        let store = makeStore()
        copy("apple"); store.poll()
        copy("https://example.com/apple"); store.poll()
        let cache = ResultsCache()
        #expect(cache.results(store.items, filter: .all, query: "apple").count == 2)
        #expect(cache.results(store.items, filter: .kind(.link), query: "apple").count == 1)
        #expect(cache.results(store.items, filter: .all, query: "zzz").isEmpty)
        store.delete(store.items[0])
        #expect(cache.results(store.items, filter: .all, query: "apple").count == 1) // same query, new history
    }

    @Test func systemHelpersAreNotSources() {
        #expect(AppIcons.isSystemHelper("com.apple.UserNotificationCenter"))
        #expect(!AppIcons.isSystemHelper("com.apple.finder"))
        #expect(!AppIcons.isSystemHelper("com.apple.Terminal"))
    }

    @Test func skipsConcealedPausedAndIgnoredNextCopy() {
        let store = makeStore()
        copy("hunter2", extraTypes: ["org.nspasteboard.ConcealedType"])
        store.poll()
        store.isPaused = true
        copy("while paused")
        store.poll()
        store.isPaused = false
        store.ignoreNextCopy = true
        copy("skip me")
        store.poll()
        copy("keep me")
        store.poll()
        #expect(store.items.map(\.text) == ["keep me"])
        #expect(!store.ignoreNextCopy) // only skips one copy
    }

    @Test func doesNotRecaptureItsOwnCopy() {
        let store = makeStore()
        copy("one"); store.poll()
        copy("two"); store.poll()
        store.copy(store.items[1])
        store.poll()
        #expect(store.items.map(\.text) == ["one", "two"])
        #expect(pasteboard.string(forType: .string) == "one")
    }

    @Test func secretsExpireUnlessPinned() {
        let store = makeStore()
        copy("ghp_aBcDeFgHiJkLmNoPqRsTuVwXyZ0123456789"); store.poll()
        copy("sk-proj-abcdefghijklmnopqrstuvwxyz012345"); store.poll()
        #expect(store.items.allSatisfy { $0.isSecret })
        store.togglePin(store.items[0])
        store.poll(now: Date().addingTimeInterval(TimeInterval(Prefs.secretLifetime > 0 ? Prefs.secretLifetime + 1 : 1)))
        if Prefs.secretLifetime > 0 {
            #expect(store.items.map(\.text) == ["sk-proj-abcdefghijklmnopqrstuvwxyz012345"])
        }
    }

    @Test func deleteCanBeUndoneAtTheSamePlace() {
        let store = makeStore()
        for text in ["c", "b", "a"] { copy(text); store.poll() }
        let middle = store.items[1]
        store.delete(middle)
        #expect(store.items.map(\.text) == ["a", "c"])
        #expect(store.restoreDeleted(middle.id) != nil)
        #expect(store.items.map(\.text) == ["a", "b", "c"])
        #expect(store.restoreDeleted(middle.id) == nil) // only once
    }

    @Test func undoIsRefusedWhenTheSameContentCameBack() {
        let store = makeStore()
        copy("x"); store.poll()
        let item = store.items[0]
        store.delete(item)
        copy("x"); store.poll()
        #expect(store.restoreDeleted(item.id) == nil)
        #expect(store.items.count == 1)
    }

    @Test func savesAndLoadsRenamesAndPins() {
        let store = makeStore()
        copy("221B Baker Street"); store.poll()
        store.rename(store.items[0], to: "  Home address ")
        store.togglePin(store.items[0])
        store.saveNow()

        let reloaded = makeStore()
        #expect(reloaded.items.count == 1)
        #expect(reloaded.items[0].name == "Home address")
        #expect(reloaded.items[0].pinned)
        store.rename(store.items[0], to: "   ")
        #expect(store.items[0].name == nil) // empty name removes it
    }

    /// The delayed background save (not just the one at quit) must work. In Swift 6 mode it once trapped
    /// because its closure was treated as main-actor code running on the save queue.
    @Test func backgroundSaveReachesDisk() async throws {
        let store = makeStore()
        copy("saved in the background"); store.poll()
        try await Task.sleep(for: .seconds(2)) // saves run one second after the last change
        #expect(makeStore().items.map(\.text) == ["saved in the background"])
        #expect(store.problem == nil)
    }

    /// Images are converted, saved and scanned for text on background tasks, then handed back to the store.
    @Test func capturesImagesInTheBackground() async throws {
        let store = makeStore()
        let image = NSImage(size: NSSize(width: 40, height: 20), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            return true
        }
        let png = try #require(image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) })
        pasteboard.declareTypes([.png], owner: nil)
        pasteboard.setData(png, forType: .png)
        store.poll()
        for _ in 0..<40 where store.items.first?.ocrText == nil { try await Task.sleep(for: .milliseconds(100)) }
        let item = try #require(store.items.first)
        #expect(item.kind == .image)
        #expect(FileManager.default.fileExists(atPath: try #require(store.imageURL(for: item)).path))
        #expect(item.ocrText == "") // scanned once, nothing found
    }

    @Test func unreadableHistoryIsSetAsideNotOverwritten() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: directory.appendingPathComponent("history.json"))
        let store = makeStore()
        #expect(store.items.isEmpty)
        #expect(store.problem != nil)
        let kept = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("history-unreadable-") }
        #expect(kept.count == 1)
    }

    @Test func pasteAsAndJoinedCopies() {
        let store = makeStore()
        copy("https://example.com/?id=1&utm_source=x"); store.poll()
        copy("second"); store.poll()
        store.copy(store.items[1], transform: .cleanLink)
        #expect(pasteboard.string(forType: .string) == "https://example.com/?id=1")
        store.copyJoined(store.items, separator: "\t")
        // Copying moved the link to the top, so it comes first.
        #expect(pasteboard.string(forType: .string) == "https://example.com/?id=1&utm_source=x\tsecond")
        store.poll()
        #expect(store.items.count == 2) // neither copy was captured as a new clip
    }
}

private func SHA256Hex(_ text: String) -> String {
    SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
}
