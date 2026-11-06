import AppIntents

// Actions for the Shortcuts app and Spotlight. Clips that look like secrets are never handed out:
// an automation shouldn't be able to read an API key ClipStash is about to delete.

/// The text of a clip as Shortcuts sees it: text and links as they are, files as their paths.
private func shortcutText(_ item: ClipItem) -> String? {
    guard !item.isSecret else { return nil }
    switch item.kind {
    case .text, .link: return item.text
    case .files: return item.filePaths?.joined(separator: "\n")
    case .image: return item.ocrText.flatMap { $0.isEmpty ? nil : $0 }
    }
}

struct GetLatestClipIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Latest Clip"
    static let description = IntentDescription("Returns the most recent clip in your ClipStash history as text.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        guard let text = HistoryStore.shared.items.lazy.compactMap(shortcutText).first else {
            throw ClipIntentError.empty
        }
        return .result(value: text)
    }
}

struct SearchClipsIntent: AppIntent {
    static let title: LocalizedStringResource = "Search Clipboard History"
    static let description = IntentDescription("Finds clips that contain all the words you give, newest first.")

    @Parameter(title: "Search For")
    var query: String

    @Parameter(title: "Limit", default: 10, inclusiveRange: (1, 100))
    var limit: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Search clipboard history for \(\.$query)") { \.$limit }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[String]> {
        let matches = HistoryStore.shared.items.lazy
            .filter { searchMatches($0, query) }
            .compactMap(shortcutText)
            .prefix(limit)
        return .result(value: Array(matches))
    }
}

struct CopyClipIntent: AppIntent {
    static let title: LocalizedStringResource = "Copy Clip"
    static let description = IntentDescription("Puts a clip from your history back on the clipboard. 1 is the most recent.")

    @Parameter(title: "Position", default: 1, inclusiveRange: (1, 1000))
    var position: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Copy clip number \(\.$position)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = HistoryStore.shared
        guard store.items.indices.contains(position - 1) else { throw ClipIntentError.noSuchClip(position) }
        if case .failed(let message) = store.copy(store.items[position - 1]) {
            throw ClipIntentError.couldNotCopy(message)
        }
        return .result()
    }
}

struct SetCapturingIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause or Resume Capturing"
    static let description = IntentDescription("Stops or restarts saving what you copy.")

    @Parameter(title: "Capture Copies", default: false)
    var capturing: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Set capturing to \(\.$capturing)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        HistoryStore.shared.isPaused = !capturing
        return .result()
    }
}

struct OpenQuickPasteIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Quick Paste"
    static let description = IntentDescription("Opens the Quick Paste panel over the app you're using.")

    @MainActor
    func perform() async throws -> some IntentResult {
        QuickPanel.shared.show()
        return .result()
    }
}

enum ClipIntentError: Error, CustomLocalizedStringResourceConvertible {
    case empty, noSuchClip(Int), couldNotCopy(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .empty: return "Your clipboard history is empty."
        case .noSuchClip(let position): return "There's no clip number \(position) in your history."
        case .couldNotCopy(let message): return "Couldn't copy the clip. \(message)"
        }
    }
}

/// Ready-made shortcuts, available in Shortcuts and Spotlight without any setup.
struct ClipStashShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: GetLatestClipIntent(), phrases: ["Get my latest clip from \(.applicationName)"],
                    shortTitle: "Latest Clip", systemImageName: "doc.on.clipboard")
        AppShortcut(intent: SearchClipsIntent(), phrases: ["Search \(.applicationName)"],
                    shortTitle: "Search Clips", systemImageName: "magnifyingglass")
        AppShortcut(intent: OpenQuickPasteIntent(), phrases: ["Open Quick Paste in \(.applicationName)"],
                    shortTitle: "Quick Paste", systemImageName: "bolt")
    }
}
