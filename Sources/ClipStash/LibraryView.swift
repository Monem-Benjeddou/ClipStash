import AppKit
import QuickLook
import SwiftUI

enum LibraryFilter: Hashable {
    case all, pinned
    case kind(ClipItem.Kind)
    case source(String)

    func matches(_ item: ClipItem) -> Bool {
        switch self {
        case .all: return true
        case .pinned: return item.pinned
        case .kind(let kind): return item.kind == kind
        case .source(let bundleID): return item.sourceBundleID == bundleID
        }
    }
}

/// Every word must appear in one of the item's fields. Ignores case and accents, and compares in place
/// instead of lowercasing a copy of every clip's full text on each keystroke.
func searchMatches(_ item: ClipItem, _ query: String) -> Bool {
    let terms = query.split(separator: " ")
    guard !terms.isEmpty else { return true }
    let fields = [item.name, item.isSecret ? nil : item.title, item.ocrText, item.filePaths?.joined(separator: " "),
                  item.sourceName, item.kind.label].compactMap { $0 }
    return terms.allSatisfy { term in fields.contains { $0.localizedStandardContains(term) } }
}

/// Remembers the last filtered list. Views ask for it several times per redraw (and on every
/// selection change), and filtering looks through every clip's full text.
@MainActor
final class ResultsCache {
    private var last: (items: [ClipItem], filter: LibraryFilter, query: String, results: [ClipItem])?

    func results(_ items: [ClipItem], filter: LibraryFilter, query: String) -> [ClipItem] {
        // Array == returns at once for an unchanged array (same storage), so a hit costs nothing.
        if let last, last.filter == filter, last.query == query, last.items == items { return last.results }
        let results = items.filter { filter.matches($0) && searchMatches($0, query) }
        last = (items, filter, query, results)
        return results
    }
}

/// The list's rows, apart from the selection: selecting a clip shouldn't re-diff a thousand rows.
private struct ClipListRows: View, Equatable {
    let results: [ClipItem]
    let showSource: Bool

    var body: some View {
        ForEach(LibraryView.dateSections(results), id: \.title) { section in
            Section(section.title) {
                ForEach(section.items) { item in
                    ClipRow(item: item, showSource: showSource).padding(.vertical, 3).tag(item.id)
                }
            }
        }
    }
}

/// What the Item menu and other commands can do to the library window's selection.
enum LibraryCommand {
    case copy, copyPlain, transform(PasteTransform), copyImageText, quickLook, open, rename, togglePin, delete
    case filter(LibraryFilter)
}

struct LibraryActions {
    let item: ClipItem?
    let perform: (LibraryCommand) -> Void
}

private struct LibraryActionsKey: FocusedValueKey { typealias Value = LibraryActions }

extension FocusedValues {
    var libraryActions: LibraryActions? {
        get { self[LibraryActionsKey.self] }
        set { self[LibraryActionsKey.self] = newValue }
    }
}

struct LibraryView: View {
    @Bindable var store: HistoryStore
    @State private var filter: LibraryFilter? = .all
    @State private var query = ""
    /// `query` after a short pause in typing, so each keystroke doesn't refilter and redraw the list.
    @State private var searchedQuery = ""
    @State private var resultsCache = ResultsCache()
    @State private var selection: ClipItem.ID?
    @State private var toast: Toast?
    @State private var showAllSources = false
    @State private var renaming: ClipItem?
    @State private var renameText = ""
    @State private var quickLook: URL?
    private let status = AppStatus.shared
    @Environment(\.undoManager) private var undoManager

    struct Toast: Equatable {
        let message: String
        let isError: Bool
        /// A deleted item the toast offers to bring back.
        var undoItem: ClipItem.ID? = nil
    }

    private var results: [ClipItem] {
        resultsCache.results(store.items, filter: filter ?? .all, query: searchedQuery)
    }

    private var selectedItem: ClipItem? { selection.flatMap { id in store.items.first { $0.id == id } } }

    var body: some View {
        let results = self.results
        NavigationSplitView {
            sidebar
        } content: {
            clipList(results)
        } detail: {
            detail
                .safeAreaInset(edge: .top, spacing: 0) { banners }
                .toolbar { itemToolbar }
        }
        .searchable(text: $query, placement: .toolbar, prompt: "Search clipboard history")
        .task(id: query) {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(120)) } // cleared: show everything at once
            if !Task.isCancelled { searchedQuery = query }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                HStack(spacing: 12) {
                    Label(toast.message, systemImage: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(toast.isError ? AnyShapeStyle(.orange) : AnyShapeStyle(.primary))
                    if let id = toast.undoItem {
                        Button("Undo") {
                            // A later ⌘Z for the same delete then finds nothing to restore, so this can't double up.
                            if let item = store.restoreDeleted(id) { selection = item.id }
                            withAnimation(.snappy) { self.toast = nil }
                        }
                        .buttonStyle(.borderless)
                        .fontWeight(.semibold)
                        .help("Undo the delete (⌘Z)")
                    }
                }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .glassOrMaterial(.thickMaterial, in: Capsule())
                    .shadow(color: usesLiquidGlass ? .clear : .black.opacity(0.2), radius: 6, y: 2)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .quickLookPreview($quickLook)
        .alert("Rename Item", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") { if let renaming { store.rename(renaming, to: renameText) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The name is shown in the list and can be searched. Leave it empty to remove it.")
        }
        .focusedSceneValue(\.libraryActions, LibraryActions(item: selectedItem, perform: perform))
        .frame(minWidth: 900, minHeight: 520)
    }

    // MARK: Sidebar

    private var sidebar: some View {
        let counts = filterCounts
        return List(selection: $filter) {
            Section("Library") {
                sidebarRow("All Items", "tray.full", .all, counts)
                sidebarRow("Pinned", "pin", .pinned, counts)
            }
            Section("Types") {
                ForEach([ClipItem.Kind.text, .link, .image, .files], id: \.self) { kind in
                    sidebarRow(kind.pluralLabel, kind.symbol, .kind(kind), counts)
                }
            }
            let allSources = store.sources.filter { !AppIcons.isSystemHelper($0.bundleID) }
            if !allSources.isEmpty {
                Section("Sources") {
                    ForEach(showAllSources ? allSources : Array(allSources.prefix(12))) { source in
                        Label {
                            Text(source.name)
                        } icon: {
                            if let icon = AppIcons.icon(for: source.bundleID) {
                                Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                            } else {
                                Image(systemName: "app")
                            }
                        }
                        .badge(source.count)
                        .tag(LibraryFilter.source(source.bundleID))
                    }
                    if allSources.count > 12 {
                        Button(showAllSources ? "Show Fewer" : "Show All \(allSources.count)") { showAllSources.toggle() }
                            .buttonStyle(.link)
                            .font(.caption)
                    }
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 260)
        // App-wide controls live here, not in the toolbar, so the toolbar only holds actions for the selected item.
        .bottomBar {
                HStack(spacing: 8) {
                    Toggle(isOn: Binding(get: { !store.isPaused }, set: { store.isPaused = !$0 })) {
                        Text(store.isPaused ? "Paused" : "Capturing")
                            .foregroundStyle(store.isPaused ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .help(store.isPaused ? "Resume capturing (⌥⌘P)" : "Pause capturing (⌥⌘P)")
                    Spacer()
                    Button { QuickPanel.shared.show() } label: { Image(systemName: "bolt.fill") }
                        .buttonStyle(.borderless)
                        .help("Quick Paste (\(Prefs.hotKey.display))")
                        .accessibilityLabel("Quick Paste")
                }
                .font(.caption)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
    }

    /// All sidebar badge counts in one pass over the history, instead of one pass per row.
    private var filterCounts: [LibraryFilter: Int] {
        var counts: [LibraryFilter: Int] = [.all: store.items.count]
        for item in store.items {
            counts[.kind(item.kind), default: 0] += 1
            if item.pinned { counts[.pinned, default: 0] += 1 }
        }
        return counts
    }

    private func sidebarRow(_ title: String, _ symbol: String, _ value: LibraryFilter, _ counts: [LibraryFilter: Int]) -> some View {
        Label(title, systemImage: symbol)
            .badge(counts[value] ?? 0)
            .tag(value)
    }

    // MARK: List

    private func clipList(_ results: [ClipItem]) -> some View {
        let showSource: Bool = { if case .source = filter { return false } else { return true } }()
        return List(selection: $selection) {
            // No .equatable() here: it turns all the rows into one list row, which can't be selected.
            ClipListRows(results: results, showSource: showSource)
        }
        .contextMenu(forSelectionType: ClipItem.ID.self) { ids in
            if let item = ids.first.flatMap({ id in store.items.first { $0.id == id } }) {
                itemActions(item)
            }
        } primaryAction: { ids in
            if let item = ids.first.flatMap({ id in store.items.first { $0.id == id } }) { copy(item) }
        }
        .onDeleteCommand { if let item = selectedItem { delete(item) } }
        .onKeyPress(.space) { // Quick Look, as in Finder
            perform(.quickLook)
            return .handled
        }
        .overlay {
            if results.isEmpty {
                if !searchedQuery.isEmpty {
                    ContentUnavailableView.search(text: searchedQuery)
                } else if store.items.isEmpty {
                    ContentUnavailableView("Nothing Copied Yet", systemImage: "doc.on.clipboard",
                                           description: Text("Everything you copy shows up here. Press \(Prefs.hotKey.display) anywhere to paste from your history."))
                } else {
                    ContentUnavailableView("No Items", systemImage: "tray")
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 480)
        .navigationTitle(title)
        .navigationSubtitle(String(localized: "\(results.count) items"))
        .onChange(of: filter) { _, _ in selection = self.results.first?.id }
        .onAppear { if selection == nil { selection = results.first?.id } }
    }

    /// Groups items (newest first) under Today, Yesterday, Previous 7 Days, Previous 30 Days and Older, as Notes and Safari do.
    static func dateSections(_ items: [ClipItem], now: Date = .now) -> [(title: String, items: [ClipItem])] {
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: now)
        func title(_ date: Date) -> String {
            if date >= startOfToday { return String(localized: "Today") }
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: startOfToday).day ?? 0
            switch days {
            case ...1: return String(localized: "Yesterday")
            case ...7: return String(localized: "Previous 7 Days")
            case ...30: return String(localized: "Previous 30 Days")
            default: return String(localized: "Older")
            }
        }
        var sections: [(title: String, items: [ClipItem])] = []
        for item in items {
            let name = title(item.date)
            if let index = sections.firstIndex(where: { $0.title == name }) {
                sections[index].items.append(item)
            } else {
                sections.append((name, [item]))
            }
        }
        return sections
    }

    private var title: String {
        switch filter ?? .all {
        case .all: return String(localized: "All Items")
        case .pinned: return String(localized: "Pinned")
        case .kind(let kind): return kind.pluralLabel
        case .source(let id): return store.sources.first { $0.bundleID == id }?.name ?? String(localized: "Source")
        }
    }

    // MARK: Detail

    @ViewBuilder private var detail: some View {
        if let item = selectedItem {
            ClipPreview(item: item) // reused, not recreated per selection: its text view handles new text cheaply
        } else {
            ContentUnavailableView("No Selection", systemImage: "doc.on.clipboard",
                                   description: Text("Select an item to preview it."))
        }
    }

    private var isPinned: Bool { selectedItem?.pinned == true }

    /// The item's actions live in the toolbar (glass on macOS 26), like Finder and Mail; the rarer ones in a menu.
    /// Built once and acting on the current selection: per-item buttons made AppKit rebuild the whole
    /// toolbar on every selection, a quarter of the time it took to move through the list.
    @ToolbarContentBuilder private var itemToolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button { perform(.copy) } label: { Label("Copy", systemImage: "doc.on.doc") }
                .help("Copy (↩)")
                .disabled(selectedItem == nil)
            Button { perform(.togglePin) } label: {
                Label(isPinned ? "Unpin" : "Pin", systemImage: isPinned ? "pin.slash" : "pin")
            }
            .help(isPinned ? "Unpin (⌘P)" : "Pin (⌘P)")
            .disabled(selectedItem == nil)
            Menu {
                if let item = selectedItem { itemActions(item, includeBasics: false) }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .help("More actions")
            .disabled(selectedItem == nil)
            Button(role: .destructive) { perform(.delete) } label: { Label("Delete", systemImage: "trash") }
                .help("Delete (⌘⌫)")
                .disabled(selectedItem == nil)
        }
    }

    @ViewBuilder private func itemActions(_ item: ClipItem, includeBasics: Bool = true) -> some View {
        let isText = item.kind == .text || item.kind == .link
        if includeBasics { Button("Copy") { copy(item) } }
        if isText { Button("Copy as Plain Text") { copy(item, plain: true) } }
        let transforms = isText && !item.isSecret ? PasteTransform.allCases.filter { $0.apply(item.text ?? "") != nil } : []
        if !transforms.isEmpty {
            Menu("Copy As") {
                ForEach(transforms) { transform in Button(transform.title) { perform(.transform(transform)) } }
            }
        }
        if let text = item.ocrText, !text.isEmpty { Button("Copy Text from Image") { perform(.copyImageText) } }
        Divider()
        Button("Quick Look") { perform(.quickLook) }
        if item.url != nil { Button("Open Link") { perform(.open) } }
        if item.kind == .files { Button("Show in Finder") { perform(.open) } }
        Button("Rename…") { perform(.rename) }
        if includeBasics {
            Button(item.pinned ? "Unpin" : "Pin") { store.togglePin(item) }
            Divider()
            Button("Delete", role: .destructive) { delete(item) }
        }
    }

    // MARK: Actions

    private func perform(_ command: LibraryCommand) {
        if case .filter(let value) = command {
            filter = value
            return
        }
        guard let item = selectedItem else { return }
        switch command {
        case .copy: copy(item)
        case .copyPlain: copy(item, plain: true)
        case .transform(let transform): copy(item, transform: transform)
        case .copyImageText:
            if let text = item.ocrText, !text.isEmpty {
                store.copyString(text)
                show(Toast(message: String(localized: "Copied the text in this image"), isError: false))
            }
        case .quickLook: quickLook = quickLook == nil ? quickLookURL(for: item, in: store) : nil
        case .open:
            if let url = item.url {
                NSWorkspace.shared.open(url)
            } else if item.kind == .files, let paths = item.filePaths {
                NSWorkspace.shared.activateFileViewerSelecting(paths.map { URL(fileURLWithPath: $0) })
            }
        case .rename:
            renameText = item.name ?? ""
            renaming = item
        case .togglePin: store.togglePin(item)
        case .delete: delete(item)
        case .filter: break
        }
    }

    private func copy(_ item: ClipItem, plain: Bool = false, transform: PasteTransform? = nil) {
        switch store.copy(item, plainText: plain, transform: transform) {
        case .copied:
            selection = item.id
            show(Toast(message: transform.map { String(localized: "Copied as \($0.title)") }
                        ?? (plain ? String(localized: "Copied as plain text") : String(localized: "Copied")), isError: false))
        case .copiedWithWarning(let message):
            selection = item.id
            show(Toast(message: String(localized: "Copied. \(message)"), isError: true))
        case .failed(let message):
            show(Toast(message: String(localized: "Couldn't copy. \(message)"), isError: true))
        }
    }

    @ViewBuilder private var banners: some View {
        VStack(spacing: 0) {
            if store.inSafeMode {
                Banner(symbol: "lifepreserver", tint: .orange,
                       message: String(localized: "ClipStash quit unexpectedly twice right after starting, so capturing is paused. Your history is safe."),
                       action: (String(localized: "Resume Capturing"), { store.leaveSafeMode() }), dismiss: nil)
            } else if let notice = store.crashNotice {
                Banner(symbol: "arrow.clockwise.circle.fill", tint: .blue,
                       message: String(localized: "\(notice). Your history is safe."), dismiss: { store.crashNotice = nil })
            }
            if let problem = store.problem {
                Banner(symbol: "exclamationmark.triangle.fill", tint: .orange, message: problem) { store.problem = nil }
            }
            if let conflict = status.hotKeyConflict {
                Banner(symbol: "keyboard", tint: .yellow,
                       message: String(localized: "\(conflict.display) is used by another app, so Quick Paste has no shortcut. Pick another one in Settings."),
                       dismiss: nil)
            }
        }
    }

    /// Deletes and registers an undo (⌘Z, Edit › Undo Delete).
    private func delete(_ item: ClipItem) {
        let list = results
        let index = list.firstIndex(of: item) ?? 0
        store.delete(item)
        let id = item.id
        // The environment's undo manager can be nil in a plain Window scene; the window always has one.
        let undo = undoManager ?? NSApp.keyWindow?.undoManager
        undo?.registerUndo(withTarget: store) { store in
            MainActor.assumeIsolated { _ = store.restoreDeleted(id) }
        }
        undo?.setActionName("Delete")
        let remaining = results
        selection = remaining.isEmpty ? nil : remaining[min(index, remaining.count - 1)].id
        show(Toast(message: String(localized: "Deleted"), isError: false, undoItem: id))
    }

    private func show(_ newToast: Toast) {
        withAnimation(.snappy) { toast = newToast }
        // Long enough to read, longer when there's something to click.
        let seconds = newToast.undoItem != nil ? 5 : newToast.isError ? 3.5 : 1.4
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            withAnimation(.snappy) { if toast == newToast { toast = nil } }
        }
    }
}

extension ClipItem.Kind {
    var pluralLabel: String {
        switch self {
        case .text: return String(localized: "Text")
        case .link: return String(localized: "Links")
        case .image: return String(localized: "Images")
        case .files: return String(localized: "Files")
        }
    }
}

private struct Banner: View {
    let symbol: String
    let tint: Color
    let message: String
    var action: (String, () -> Void)? = nil
    let dismiss: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer()
            if let action {
                Button(action.0, action: action.1).controlSize(.small)
            }
            if let dismiss {
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("Dismiss")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(tint.opacity(0.12))
        .overlay(alignment: .bottom) { Divider() }
    }
}
