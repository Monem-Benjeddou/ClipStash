import AppKit
import Carbon.HIToolbox
import Observation
import SwiftUI

@MainActor
@Observable
final class QuickPanelState {
    static let filters: [(LocalizedStringKey, LibraryFilter)] = [
        ("All", .all), ("Pinned", .pinned), ("Text", .kind(.text)), ("Links", .kind(.link)),
        ("Images", .kind(.image)), ("Files", .kind(.files)),
    ]

    var query = "" {
        didSet {
            guard query != oldValue else { return }
            selection = 0
            lastDeleted = nil // ⌘Z goes back to undoing typing
        }
    }
    var filter: LibraryFilter = .all { didSet { selection = 0 } }
    var selection = 0
    /// Items picked for pasting in order (⌘-click or ⇧↑↓), in the order they were picked.
    var picked: [ClipItem.ID] = []
    /// Shown in the footer when the chosen item couldn't be pasted; the panel stays open.
    var error: String?
    /// Explains why nothing was pasted when Accessibility access is missing; the panel stays open.
    var accessHint: String?
    /// While set, the search field is replaced by a field naming this item.
    var renaming: ClipItem?
    var renameText = ""
    /// Bumped on every show so the view puts focus back in the search field.
    var focusRequest = 0
    /// ⌘ is held: the ⌘1–⌘9 labels show only then, like Alfred, instead of on every row all the time.
    var commandHeld = false
    /// The row under the pointer, so a right-click opens the action menu for that row.
    @ObservationIgnored var hoveredIndex: Int?
    /// The last item deleted here, restorable with ⌘Z until the search changes.
    @ObservationIgnored var lastDeleted: ClipItem.ID?
    /// Set by the view: opens the Settings window (only SwiftUI can).
    @ObservationIgnored var openSettings: (() -> Void)?
    let store: HistoryStore

    init(store: HistoryStore) { self.store = store }

    func reset() {
        query = ""
        filter = .all
        selection = 0
        picked = []
        error = nil
        accessHint = nil
        renaming = nil
        lastDeleted = nil
        focusRequest += 1
    }

    @ObservationIgnored private let resultsCache = ResultsCache()

    var results: [ClipItem] { resultsCache.results(store.items, filter: filter, query: query) }

    var selectedItem: ClipItem? {
        let results = self.results
        return results.indices.contains(selection) ? results[selection] : nil
    }

    var pickedItems: [ClipItem] { picked.compactMap { id in store.items.first { $0.id == id } } }

    /// Moves the selection; with `extend` (⇧↑/⇧↓) the items passed over are picked for pasting in order.
    func move(_ delta: Int, extend: Bool = false) {
        error = nil
        let results = self.results
        guard !results.isEmpty else { return }
        if extend, results.indices.contains(selection), !picked.contains(results[selection].id) {
            picked.append(results[selection].id)
        }
        selection = min(max(selection + delta, 0), results.count - 1)
        if extend, !picked.contains(results[selection].id) { picked.append(results[selection].id) }
    }

    func jump(toEnd: Bool) {
        selection = toEnd ? max(results.count - 1, 0) : 0
    }

    func togglePick(_ item: ClipItem) {
        if let index = picked.firstIndex(of: item.id) { picked.remove(at: index) } else { picked.append(item.id) }
    }

    func cycleFilter(_ delta: Int) {
        let filters = Self.filters.map(\.1)
        let index = filters.firstIndex(of: filter) ?? 0
        filter = filters[(index + delta + filters.count) % filters.count]
    }
}

/// Takes keyboard focus without activating ClipStash, so the app you were in stays frontmost and receives the paste.
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// The Spotlight-style picker opened with the global shortcut.
@MainActor
final class QuickPanel: NSObject, NSWindowDelegate {
    static let shared = QuickPanel(store: .shared)

    private let store: HistoryStore
    private let state: QuickPanelState
    private let panel: FloatingPanel
    private var keyMonitor: Any?

    private init(store: HistoryStore) {
        self.store = store
        self.state = QuickPanelState(store: store)
        panel = FloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 500),
            // Borderless like Spotlight: no title bar, which on macOS 26 left a strip the glass didn't cover.
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView, .resizable],
            backing: .buffered, defer: true)
        super.init()
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.minSize = NSSize(width: 560, height: 340)
        // The SwiftUI view draws the rounded glass (or material); the window itself paints nothing.
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The glass has its own edge; the window's shadow would draw a square outline around its round corners.
        panel.hasShadow = !usesLiquidGlass
        // Built once and kept: rebuilding the view tree on every ⇧⌘V made opening slower.
        panel.contentView = NSHostingView(rootView: QuickPanelView(state: state, store: store).environment(store))
        // Remembers the size you leave it at (the position is recalculated on every show).
        panel.setFrameAutosaveName("QuickPaste")
    }

    func toggle() { panel.isVisible ? hide() : show() }

    func show() {
        state.reset()
        positionOnActiveScreen()
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
    }

    func hide() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        state.renaming = nil
        state.commandHeld = false
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) { hide() }

    private func positionOnActiveScreen() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        // A size saved on a bigger display still has to fit this one.
        let size = NSSize(width: min(panel.frame.width, visible.width - 40), height: min(panel.frame.height, visible.height - 40))
        if size != panel.frame.size { panel.setContentSize(size) }
        panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2,
                                     y: visible.minY + visible.height * 0.6 - size.height / 2))
    }

    // MARK: Actions

    func paste(_ item: ClipItem, plainText: Bool = false, transform: PasteTransform? = nil) {
        if case .failed(let message) = store.copy(item, plainText: plainText, transform: transform) {
            fail(message)
            return
        }
        finishPaste()
    }

    /// Copies without pasting (⌘↩), for pasting later or somewhere else.
    func copyOnly(_ item: ClipItem) {
        if case .failed(let message) = store.copy(item) { fail(message); return }
        hide()
    }

    /// Pastes the picked items one after another, pressing Tab (or Return) between them, as if typed.
    func pasteInOrder(_ items: [ClipItem], plainText: Bool, separatorKey: Int) {
        guard Prefs.autoPaste, Paster.isTrusted else {
            // Can't type for the user: hand them everything as one block instead.
            let outcome = store.copyJoined(items, separator: separatorKey == kVK_Tab ? "\t" : "\n")
            if case .failed(let message) = outcome { fail(message); return }
            if Prefs.autoPaste {
                state.accessHint = String(localized: "Copied \(items.count) items as one block. To paste them one by one, ClipStash needs Accessibility access.")
            } else {
                hide()
            }
            return
        }
        hide()
        let store = self.store
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80)) // let the previous app take focus back
            for (index, item) in items.enumerated() {
                if index > 0 {
                    Paster.press(CGKeyCode(separatorKey))
                    try? await Task.sleep(for: .milliseconds(80))
                }
                if case .failed = store.copy(item, plainText: plainText) {
                    NSSound.beep()
                    continue
                }
                Paster.pasteIntoFrontApp()
                // shortcut: a fixed wait for the target app to read the clipboard before the next item replaces it; make it adaptive if slow apps drop items.
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    /// Recent items in the menu bar menu behave like Quick Paste: copy, then paste if allowed.
    func pasteFromMenu(_ item: ClipItem) {
        if case .failed = store.copy(item) { NSSound.beep(); return }
        guard Prefs.autoPaste, Paster.isTrusted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { Paster.pasteIntoFrontApp() }
    }

    private func finishPaste() {
        if Prefs.autoPaste, !Paster.isTrusted, !Prefs.accessHintShown {
            // The first time, explain why nothing was pasted instead of closing silently.
            Prefs.accessHintShown = true
            state.accessHint = String(localized: "Copied. Press ⌘V to paste it, or let ClipStash paste for you.")
            return
        }
        hide()
        guard Prefs.autoPaste, Paster.isTrusted else { return } // otherwise it's copied, ready for ⌘V
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { Paster.pasteIntoFrontApp() }
    }

    private func fail(_ message: String) {
        state.error = message
        NSSound.beep()
    }

    func open(_ item: ClipItem) {
        if let url = item.url {
            NSWorkspace.shared.open(url)
        } else if item.kind == .files, let paths = item.filePaths {
            NSWorkspace.shared.activateFileViewerSelecting(paths.map { URL(fileURLWithPath: $0) })
        } else {
            return
        }
        hide()
    }

    func delete(_ item: ClipItem) {
        store.delete(item)
        state.picked.removeAll { $0 == item.id }
        state.lastDeleted = item.id
        state.selection = min(state.selection, max(state.results.count - 1, 0))
    }

    private func undoDelete() {
        guard let id = state.lastDeleted else { return }
        state.lastDeleted = nil
        guard let item = store.restoreDeleted(id) else { NSSound.beep(); return }
        if let index = state.results.firstIndex(where: { $0.id == item.id }) { state.selection = index }
    }

    func startRename(_ item: ClipItem) {
        state.renameText = item.name ?? ""
        state.renaming = item
    }

    private func finishRename(save: Bool) {
        if save, let item = state.renaming { store.rename(item, to: state.renameText) }
        state.renaming = nil
        state.focusRequest += 1
    }

    private func openSettings() {
        hide()
        NSApp.activate()
        state.openSettings?()
    }

    // MARK: Keyboard

    private func installKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) } // shown again while visible: don't stack monitors
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .rightMouseDown]) { [weak self] event in
            guard let self, self.panel.isKeyWindow else { return event }
            switch event.type {
            case .flagsChanged:
                let held = event.modifierFlags.contains(.command)
                if self.state.commandHeld != held { self.state.commandHeld = held }
                return event
            case .rightMouseDown:
                // Right-click a row: select it and open the same action menu as ⌘K, at the pointer.
                guard event.window === self.panel, let index = self.state.hoveredIndex else { return event }
                self.state.selection = index
                self.showActions(at: event.locationInWindow)
                return nil
            default:
                return self.handle(event) ? nil : event
            }
        }
    }

    /// Returns true if the key was consumed. Keys the search field needs (⌘A, ⌘C, ⌘V, ⌘X, ⌥⌫, ⌘←/→,
    /// and ⌘⌫ or ⌘Z while there's text) are left to it.
    private func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let command = flags.contains(.command), shift = flags.contains(.shift)
        let keyCode = Int(event.keyCode)

        if state.renaming != nil {
            switch keyCode {
            case kVK_Return, kVK_ANSI_KeypadEnter: finishRename(save: true); return true
            case kVK_Escape: finishRename(save: false); return true
            default: return false
            }
        }

        switch keyCode {
        case kVK_DownArrow:
            if command { state.jump(toEnd: true) } else { state.move(1, extend: shift) }
            return true
        case kVK_UpArrow:
            if command { state.jump(toEnd: false) } else { state.move(-1, extend: shift) }
            return true
        case kVK_Escape:
            // Like Spotlight: clear first, close second.
            if state.accessHint != nil { hide() }
            else if !state.picked.isEmpty { state.picked = [] }
            else if !state.query.isEmpty { state.query = "" }
            else { hide() }
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            let picked = state.pickedItems
            if picked.count > 1 {
                pasteInOrder(picked, plainText: shift, separatorKey: flags.contains(.option) ? kVK_Return : kVK_Tab)
            } else if let item = picked.first ?? state.selectedItem {
                if command { copyOnly(item) } else { paste(item, plainText: shift) }
            }
            return true
        case kVK_Tab:
            state.cycleFilter(shift ? -1 : 1)
            return true
        case kVK_Delete where command && state.query.isEmpty:
            if let item = state.selectedItem { delete(item) }
            return true
        default:
            break
        }

        guard let chars = event.charactersIgnoringModifiers?.lowercased() else { return false }
        if flags.contains(.control), !command, chars == "x" {
            if let item = state.selectedItem { delete(item) }
            return true
        }
        guard command else { return false }
        switch chars {
        case "k": showActions(); return true
        case "p": if let item = state.selectedItem { store.togglePin(item) }; return true
        case "o": if let item = state.selectedItem { open(item) }; return true
        case "r" where !shift: if let item = state.selectedItem { startRename(item) }; return true
        case ",": openSettings(); return true
        case "z" where state.lastDeleted != nil: undoDelete(); return true
        default: break
        }
        if let digit = Int(chars), (1...9).contains(digit) {
            let results = state.results
            if results.indices.contains(digit - 1) { paste(results[digit - 1]) }
            return true
        }
        return false
    }

    // MARK: Action menu (⌘K)

    /// Every action for the selected item, with its shortcut, so nobody has to learn them from a README.
    /// `windowPoint` is where a right-click happened; otherwise the menu opens by the footer's ⌘K hint.
    private func showActions(at windowPoint: NSPoint? = nil) {
        guard let item = state.selectedItem, let view = panel.contentView else { return }
        let menu = NSMenu()
        let picked = state.pickedItems
        let isText = item.kind == .text || item.kind == .link

        if picked.count > 1 {
            menu.addItem(ActionItem(String(localized: "Paste \(picked.count) Items in Order"), key: "\r", modifiers: []) { [self] in
                pasteInOrder(picked, plainText: false, separatorKey: kVK_Tab)
            })
            menu.addItem(ActionItem(String(localized: "Paste One per Line"), key: "\r", modifiers: .option) { [self] in
                pasteInOrder(picked, plainText: false, separatorKey: kVK_Return)
            })
            menu.addItem(ActionItem(String(localized: "Copy \(picked.count) Items as One Block")) { [self] in
                store.copyJoined(picked, separator: "\n")
                hide()
            })
            menu.addItem(.separator())
        } else {
            menu.addItem(ActionItem(String(localized: "Paste"), key: "\r", modifiers: []) { [self] in paste(item) })
            if isText {
                menu.addItem(ActionItem(String(localized: "Paste as Plain Text"), key: "\r", modifiers: .shift) { [self] in paste(item, plainText: true) })
            }
            let transforms = isText && !item.isSecret ? PasteTransform.allCases.filter { $0.apply(item.text ?? "") != nil } : []
            if !transforms.isEmpty {
                let submenu = NSMenu()
                for transform in transforms {
                    submenu.addItem(ActionItem(transform.title) { [self] in paste(item, transform: transform) })
                }
                let pasteAs = NSMenuItem(title: String(localized: "Paste As"), action: nil, keyEquivalent: "")
                pasteAs.submenu = submenu
                menu.addItem(pasteAs)
            }
            menu.addItem(ActionItem(String(localized: "Copy Without Pasting"), key: "\r", modifiers: .command) { [self] in copyOnly(item) })
            menu.addItem(.separator())
        }

        if item.url != nil {
            menu.addItem(ActionItem(String(localized: "Open Link"), key: "o") { [self] in open(item) })
        } else if item.kind == .files {
            menu.addItem(ActionItem(String(localized: "Show in Finder"), key: "o") { [self] in open(item) })
        }
        if let text = item.ocrText, !text.isEmpty {
            menu.addItem(ActionItem(String(localized: "Copy Text from Image")) { [self] in
                store.copyString(text)
                hide()
            })
        }
        menu.addItem(ActionItem(String(localized: "Rename…"), key: "r") { [self] in startRename(item) })
        menu.addItem(ActionItem(item.pinned ? String(localized: "Unpin") : String(localized: "Pin"), key: "p") { [self] in store.togglePin(item) })
        menu.addItem(ActionItem(String(localized: "Delete"), key: "x", modifiers: .control) { [self] in delete(item) })
        menu.addItem(.separator())
        menu.addItem(ActionItem(String(localized: "Settings…"), key: ",") { [self] in openSettings() })

        let bounds = view.bounds
        let point = windowPoint.map { view.convert($0, from: nil) }
            ?? NSPoint(x: 16, y: view.isFlipped ? bounds.maxY - 36 : 36)
        menu.popUp(positioning: nil, at: point, in: view)
        // The menu swallowed the ⌘ release (or ⌘ is still down): re-read it so the labels don't stick.
        state.commandHeld = NSEvent.modifierFlags.contains(.command)
    }
}

/// A menu item that runs a closure.
private final class ActionItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, key: String = "", modifiers: NSEvent.ModifierFlags = .command, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        keyEquivalentModifierMask = modifiers
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func run() { handler() }
}

private struct QuickPanelView: View {
    @Bindable var state: QuickPanelState
    let store: HistoryStore
    @FocusState private var searchFocused: Bool
    @FocusState private var renameFocused: Bool
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let results = state.results
        VStack(spacing: 0) {
            topBar
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 10)

            Divider()

            if results.isEmpty {
                ContentUnavailableView(store.items.isEmpty ? "Nothing Copied Yet" : "No Matches",
                                       systemImage: store.items.isEmpty ? "doc.on.clipboard" : "magnifyingglass",
                                       description: Text(store.items.isEmpty ? "Copy something and it will appear here." : "Try a different search."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    list(results).frame(width: 340)
                    Divider()
                    if let item = state.selectedItem { ClipPreview(item: item) }
                }
            }

            if let hint = state.accessHint {
                Divider()
                HStack(spacing: 10) {
                    Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
                    Text(hint).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Allow Pasting…") { Paster.requestTrust() }
                    Button("Done") { QuickPanel.shared.hide() }.keyboardShortcut(.cancelAction)
                }
                .controlSize(.small)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
            }

            Divider()
            footer(results)
        }
        // Content starts under the hidden title bar instead of leaving an empty strip above the search field.
        .ignoresSafeArea(.container, edges: .top)
        .glassOrMaterial(.regularMaterial, in: RoundedRectangle(cornerRadius: usesLiquidGlass ? 22 : 12, style: .continuous))
        .onAppear {
            searchFocused = true
            state.openSettings = { openSettings() }
        }
        .onChange(of: state.focusRequest) { _, _ in searchFocused = true }
        .onChange(of: state.filter) { _, _ in searchFocused = true } // clicking the picker shouldn't strand the keyboard
        .onChange(of: state.renaming?.id) { _, id in
            if id != nil { renameFocused = true } else { searchFocused = true }
        }
    }

    @ViewBuilder private var topBar: some View {
        if let item = state.renaming {
            HStack(spacing: 10) {
                Image(systemName: "pencil").font(.title3).foregroundStyle(.secondary)
                TextField("Name for “\(item.rowTitle.prefix(40))”", text: $state.renameText)
                    .textFieldStyle(.plain)
                    .font(.title2)
                    .focused($renameFocused)
                Text("↩ Save   esc Cancel").font(.caption).foregroundStyle(.secondary)
            }
        } else {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.title3).foregroundStyle(.secondary)
                TextField(searchPrompt, text: $state.query)
                    .textFieldStyle(.plain)
                    .font(.title2)
                    .focused($searchFocused)
                if store.isPaused {
                    Image(systemName: "pause.circle.fill").foregroundStyle(.orange)
                        .help("Capturing is paused").accessibilityLabel("Capturing is paused")
                }
                FilterIcons(filter: $state.filter)
            }
        }
    }

    /// Names the active filter, so it's clear what's being searched.
    private var searchPrompt: LocalizedStringKey {
        switch state.filter {
        case .pinned: return "Search pinned"
        case .kind(.text): return "Search text"
        case .kind(.link): return "Search links"
        case .kind(.image): return "Search images"
        case .kind(.files): return "Search files"
        default: return "Search clipboard history"
        }
    }

    private func list(_ results: [ClipItem]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
                        row(item, at: index)
                    }
                }
                .padding(8)
            }
            .onChange(of: state.selection) { _, newValue in
                if results.indices.contains(newValue) { proxy.scrollTo(results[newValue].id) }
            }
        }
    }

    private func row(_ item: ClipItem, at index: Int) -> some View {
        let selected = index == state.selection
        let order = state.picked.firstIndex(of: item.id).map { $0 + 1 }
        // A soft tint, like Spotlight on macOS 26: the content stays the loudest thing in the row.
        let highlight = selected ? Color.accentColor.opacity(0.22) : Color.clear
        return ClipRow(item: item, shortcutIndex: state.commandHeld ? index : nil, pickOrder: order)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 10).fill(highlight))
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { state.hoveredIndex = index } else if state.hoveredIndex == index { state.hoveredIndex = nil }
            }
            .id(item.id)
            .onTapGesture(count: 2) { QuickPanel.shared.paste(item) }
            .simultaneousGesture(TapGesture().onEnded {
                // ⌘-click picks items for pasting in order, like selecting in Finder.
                if NSEvent.modifierFlags.contains(.command) { state.togglePick(item) }
                state.selection = index
            })
            .modifier(RowAccessibility(item: item, selected: selected, order: order, store: store))
    }

    private func footer(_ results: [ClipItem]) -> some View {
        HStack(spacing: 16) {
            if state.picked.count > 1 {
                KeyHint(keys: "↩", label: "Paste \(state.picked.count) in order")
                KeyHint(keys: "⌥↩", label: "One per line")
            } else {
                KeyHint(keys: "↩", label: "Paste")
                KeyHint(keys: "⇧↩", label: "Plain text")
            }
            KeyHint(keys: "⌘K", label: "Actions")
            Spacer()
            if let error = state.error {
                Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).lineLimit(1)
            } else {
                let total = store.items.count
                Group {
                    if results.count == total { Text("\(total) items") } else { Text("\(results.count) of \(total)") }
                }
                .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }
}

/// Spotlight-style filters: small borderless icons at the end of the search field. Click one to
/// filter, click it again for everything. Tab and ⇧Tab cycle through them from the keyboard.
private struct FilterIcons: View {
    @Binding var filter: LibraryFilter

    private static let options: [(title: LocalizedStringKey, symbol: String, filter: LibraryFilter)] = [
        ("Pinned", "pin", .pinned), ("Text", "textformat", .kind(.text)), ("Links", "link", .kind(.link)),
        ("Images", "photo", .kind(.image)), ("Files", "doc", .kind(.files)),
    ]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Self.options, id: \.symbol) { option in
                FilterIcon(title: option.title, symbol: option.symbol, selected: filter == option.filter) {
                    filter = filter == option.filter ? .all : option.filter
                }
            }
        }
    }
}

private struct FilterIcon: View {
    let title: LocalizedStringKey
    let symbol: String
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                .frame(width: 28, height: 28)
                .background(Circle().fill(selected ? AnyShapeStyle(Color.accentColor)
                                                    : AnyShapeStyle(Color.primary.opacity(hovering ? 0.1 : 0))))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// VoiceOver for a Quick Paste row: one element, its selected state, and the main actions.
private struct RowAccessibility: ViewModifier {
    let item: ClipItem
    let selected: Bool
    let order: Int?
    let store: HistoryStore

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityHint(order.map { "Picked \($0) for pasting in order" } ?? "")
            .accessibilityAction(named: "Paste") { QuickPanel.shared.paste(item) }
            .accessibilityAction(named: "Paste as Plain Text") { QuickPanel.shared.paste(item, plainText: true) }
            .accessibilityAction(named: item.pinned ? "Unpin" : "Pin") { store.togglePin(item) }
            .accessibilityAction(named: "Delete") { QuickPanel.shared.delete(item) }
    }
}

private struct KeyHint: View {
    let keys: String
    let label: LocalizedStringKey

    var body: some View {
        HStack(spacing: 4) {
            Text(keys).fontWeight(.semibold).foregroundStyle(.primary.opacity(0.7))
            Text(label).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
