import Observation
import SwiftUI

/// App-wide state that isn't clipboard data.
@MainActor
@Observable
final class AppStatus {
    static let shared = AppStatus()
    /// Set when the chosen Quick Paste shortcut couldn't be registered (usually taken by another app).
    var hotKeyConflict: HotKeyPreset?
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var hotKey: HotKey?
    private var registeredPreset: HotKeyPreset?
    private var defaultsObserver: NSObjectProtocol?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Always open the main window at launch instead of restoring a "closed" state from the last quit.
        UserDefaults.standard.register(defaults: ["NSQuitAlwaysKeepsWindows": false])
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Stability.didFinishLaunching()
        DockIcon.shared.isEnabled = { Prefs.showInDock }
        DockIcon.shared.start()
        registerHotKey()
        // Re-register when the shortcut is changed in Settings.
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.registerHotKey() }
        }
        // Debug aid (used for screenshots): `open ClipStash.app --args -showQuickPanelOnLaunch YES`
        if UserDefaults.standard.bool(forKey: "showQuickPanelOnLaunch") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { QuickPanel.shared.show() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        HistoryStore.shared.saveNow()
    }

    // Keep capturing in the background after the window is closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func registerHotKey() {
        let preset = Prefs.hotKey
        guard preset != registeredPreset else { return }
        registeredPreset = preset
        hotKey = nil
        let hotKey = HotKey(keyCode: preset.keyCode, modifiers: preset.modifiers) { QuickPanel.shared.toggle() }
        self.hotKey = hotKey
        AppStatus.shared.hotKeyConflict = hotKey.isRegistered ? nil : preset
        if !hotKey.isRegistered { log.error("Shortcut \(preset.display, privacy: .public) is taken by another app") }
    }
}

@main
struct ClipStashApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var store: HistoryStore

    init() {
        Stability.start() // before anything else, so crashes and hangs from here on are caught
        _store = State(initialValue: HistoryStore.shared)
    }

    var body: some Scene {
        Window("ClipStash", id: "library") {
            LibraryView(store: store).environment(store)
        }
        .defaultSize(width: 1080, height: 660)
        .windowToolbarStyle(.unified)
        .commands { ClipCommands(store: store) }

        Settings {
            SettingsView(store: store).environment(store)
        }

        MenuBarExtra("ClipStash", systemImage: store.isPaused ? "pause.circle" : "list.clipboard") {
            MenuBarMenu(store: store).environment(store)
        }
    }
}

/// The library's menu bar commands. Every shortcut in the window is listed here, so it can be found in
/// the menus (and Help › Search) instead of only in the README.
private struct ClipCommands: Commands {
    @Bindable var store: HistoryStore
    @FocusedValue(\.libraryActions) private var actions

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Quick Paste") { QuickPanel.shared.show() }
                .keyboardShortcut(Prefs.hotKey.keyEquivalent, modifiers: Prefs.hotKey.eventModifiers)
            Divider()
            Toggle("Pause Capturing", isOn: $store.isPaused)
                .keyboardShortcut("p", modifiers: [.command, .option])
            Toggle("Ignore Next Copy", isOn: $store.ignoreNextCopy)
        }

        // ⌘C copies selected text when there is some (search field, preview) and the selected item otherwise.
        // The standard group is replaced because a plain ⌘C shortcut on a button would win over text selection.
        CommandGroup(replacing: .pasteboard) {
            Button("Cut") { send(#selector(NSText.cut(_:))) }.keyboardShortcut("x")
            Button("Copy") {
                let responder = NSApp.keyWindow?.firstResponder
                if responder is NSTableView || !send(#selector(NSText.copy(_:))) { actions?.perform(.copy) }
            }
            .keyboardShortcut("c")
            Button("Paste") { send(#selector(NSText.paste(_:))) }.keyboardShortcut("v")
            Button("Paste and Match Style") { send(#selector(NSTextView.pasteAsPlainText(_:))) }
                .keyboardShortcut("v", modifiers: [.command, .option, .shift])
            Button("Delete") {
                if NSApp.keyWindow?.firstResponder is NSTableView { actions?.perform(.delete) } else { send(#selector(NSText.delete(_:))) }
            }
            Button("Select All") { send(#selector(NSText.selectAll(_:))) }.keyboardShortcut("a")
            Divider()
            // `.searchable` gets no ⌘F of its own on macOS 14, so focus the toolbar's search field directly.
            Button("Find…") { Self.focusSearchField() }.keyboardShortcut("f")
        }

        SidebarCommands()

        CommandGroup(before: .sidebar) {
            let filters: [(LocalizedStringKey, LibraryFilter)] = [
                ("All Items", .all), ("Pinned", .pinned), ("Text", .kind(.text)), ("Links", .kind(.link)),
                ("Images", .kind(.image)), ("Files", .kind(.files)),
            ]
            ForEach(Array(filters.enumerated()), id: \.offset) { index, entry in
                Button(entry.0) { actions?.perform(.filter(entry.1)) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                    .disabled(actions == nil)
            }
            Divider()
        }

        CommandMenu("Item") {
            let item = actions?.item
            let isText = item?.kind == .text || item?.kind == .link
            Button("Copy") { actions?.perform(.copy) }
            Button("Copy as Plain Text") { actions?.perform(.copyPlain) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!isText)
            Menu("Copy As") {
                ForEach(PasteTransform.allCases) { transform in
                    Button(transform.title) { actions?.perform(.transform(transform)) }
                        .disabled(!isText || item?.isSecret == true || transform.apply(item?.text ?? "") == nil)
                }
            }
            .disabled(!isText)
            Button("Copy Text from Image") { actions?.perform(.copyImageText) }
                .disabled(item?.ocrText?.isEmpty != false)
            Divider()
            Button("Quick Look") { actions?.perform(.quickLook) }
                .keyboardShortcut("y")
            Button(item?.kind == .files ? "Show in Finder" : "Open Link") { actions?.perform(.open) }
                .keyboardShortcut("o")
                .disabled(item?.url == nil && item?.kind != .files)
            Button("Rename…") { actions?.perform(.rename) }
                .keyboardShortcut("r")
            Button(item?.pinned == true ? "Unpin" : "Pin") { actions?.perform(.togglePin) }
                .keyboardShortcut("p")
            Divider()
            // ⌘⌫ as in Finder (the list's table swallows a plain ⌫). While typing it keeps its text meaning.
            Button("Delete") {
                // Editable: the preview's read-only text view must not swallow Delete.
                if (NSApp.keyWindow?.firstResponder as? NSTextView)?.isEditable == true {
                    send(#selector(NSResponder.deleteToBeginningOfLine(_:)))
                } else {
                    actions?.perform(.delete)
                }
            }
            .keyboardShortcut(.delete, modifiers: .command)
        }
    }

    @discardableResult
    private func send(_ action: Selector) -> Bool { NSApp.sendAction(action, to: nil, from: nil) }

    @MainActor
    private static func focusSearchField() {
        guard let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.toolbar != nil }),
              let items = window.toolbar?.items else { return }
        func field(in view: NSView?) -> NSSearchField? {
            guard let view else { return nil }
            if let field = view as? NSSearchField { return field }
            return view.subviews.lazy.compactMap { field(in: $0) }.first
        }
        let search = items.lazy.compactMap { ($0 as? NSSearchToolbarItem)?.searchField ?? field(in: $0.view) }.first
        if let search { window.makeFirstResponder(search) }
    }
}

private struct MenuBarMenu: View {
    @Bindable var store: HistoryStore
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Prefs.menuSizeKey) private var size = MenuSize.compact

    var body: some View {
        Button { QuickPanel.shared.show() } label: { Label("Quick Paste", systemImage: "bolt") }
            .keyboardShortcut(Prefs.hotKey.keyEquivalent, modifiers: Prefs.hotKey.eventModifiers)
        Button {
            openWindow(id: "library")
            NSApp.activate()
        } label: {
            Label("Open ClipStash", systemImage: "macwindow")
        }

        // Pinned items are the ones kept for reuse, so they come first; Recent doesn't repeat them.
        let pinned = store.items.filter(\.pinned).prefix(size.clipCount)
        if !pinned.isEmpty {
            Divider()
            Section("Pinned") {
                ForEach(pinned) { clipButton($0) }
            }
        }
        Divider()
        Section("Recent") {
            let recent = store.items.lazy.filter { !$0.pinned }.prefix(size.clipCount) // the rest is one ⇧⌘V away
            if recent.isEmpty {
                Text("Nothing copied yet")
            }
            ForEach(Array(recent.enumerated()), id: \.element.id) { index, item in
                // ⌘1 to ⌘9; further items have no shortcut.
                clipButton(item).keyboardShortcut(index < 9 ? KeyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command) : nil)
            }
        }

        Divider()
        Toggle(isOn: $store.isPaused) { Label("Pause Capturing", systemImage: "pause.circle") }
            .keyboardShortcut("p", modifiers: [.command, .option])
        Toggle(isOn: $store.ignoreNextCopy) { Label("Ignore Next Copy", systemImage: "eye.slash") }
        Divider()
        SettingsLink { Label("Settings…", systemImage: "gearshape") }
            .keyboardShortcut(",")
        Button("Quit ClipStash") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func clipButton(_ item: ClipItem) -> some View {
        Button { QuickPanel.shared.pasteFromMenu(item) } label: {
            Label {
                Text(menuTitle(item))
            } icon: {
                Image(nsImage: menuIcon(item))
            }
        }
    }

    /// One short line: menus grow as wide as their longest item.
    private func menuTitle(_ item: ClipItem) -> String {
        let text = (item.name ?? item.rowTitle).replacingOccurrences(of: " ⏎ ", with: " ")
        let limit = size.titleLength
        return text.count > limit ? String(text.prefix(limit)).trimmingCharacters(in: .whitespaces) + "…" : text
    }

    /// The image itself, the file's icon, or the app it was copied from, at menu size. Menus draw an
    /// NSImage at its own size, so it's resized rather than framed.
    private func menuIcon(_ item: ClipItem) -> NSImage {
        let source: NSImage? = switch item.kind {
        case .image: store.imageURL(for: item).flatMap { ImageCache.shared.thumbnail($0, maxPixels: 64) }
        case .files: AppIcons.fileIcon(item.filePaths?.first ?? "/")
        case .text, .link: item.isSecret ? nil : AppIcons.icon(for: item.sourceBundleID)
        }
        let symbol = item.isSecret ? "lock" : item.kind.symbol
        let image = (source?.copy() as? NSImage) ?? NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage()
        image.size = NSSize(width: 16, height: 16)
        return image
    }
}
