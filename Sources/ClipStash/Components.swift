import AppKit
import SwiftUI

extension ClipItem.Kind {
    var label: String {
        switch self {
        case .text: return String(localized: "Text")
        case .link: return String(localized: "Link")
        case .image: return String(localized: "Image")
        case .files: return String(localized: "Files")
        }
    }

    var symbol: String {
        switch self {
        case .text: return "textformat"
        case .link: return "link"
        case .image: return "photo"
        case .files: return "doc"
        }
    }

    var tint: Color {
        switch self {
        case .text: return .blue
        case .link: return .purple
        case .image: return .orange
        case .files: return .teal
        }
    }
}

/// True when built with the macOS 26 SDK and running on macOS 26: system controls are Liquid Glass.
var usesLiquidGlass: Bool {
    #if compiler(>=6.2)
    if #available(macOS 26, *) { return true }
    #endif
    return false
}

extension View {
    /// Liquid Glass on macOS 26 (when built with its SDK), the given material before that.
    @ViewBuilder func glassOrMaterial<S: Shape>(_ material: Material, in shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(material, in: shape)
        }
        #else
        background(material, in: shape)
        #endif
    }
}

extension View {
    /// A bar pinned to the bottom of a scrolling view. On macOS 26 the content fades out under it
    /// (scroll edge effect); before that it's a classic inset with a divider and bar background.
    @ViewBuilder func bottomBar<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            safeAreaBar(edge: .bottom) { content() }
        } else {
            classicBottomBar(content)
        }
        #else
        classicBottomBar(content)
        #endif
    }

    private func classicBottomBar<Content: View>(_ content: () -> Content) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                content()
            }
            .background(.bar)
        }
    }
}

/// Square thumbnail for a clip: the image itself, the file's icon, or for text the app it came from
/// (more telling than a row of identical text symbols), falling back to a tinted symbol.
struct ClipThumbnail: View {
    let item: ClipItem
    let size: CGFloat
    var selected = false
    @Environment(HistoryStore.self) private var store

    var body: some View {
        Group {
            switch item.kind {
            case .image:
                if let url = store.imageURL(for: item), let image = ImageCache.shared.thumbnail(url) {
                    // Square first, then clip: .fill overflows its frame, so clipping its own shape left wide images spilling out.
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: size, height: size)
                        .clipShape(RoundedRectangle(cornerRadius: size * 0.22))
                } else {
                    tile(item.kind.symbol, item.kind.tint)
                }
            case .files:
                Image(nsImage: AppIcons.fileIcon(item.filePaths?.first ?? "/")).resizable()
            case .text, .link:
                if item.isSecret {
                    tile("lock.fill", .secondary)
                } else if let icon = AppIcons.icon(for: item.sourceBundleID) {
                    Image(nsImage: icon).resizable()
                } else {
                    tile(item.kind.symbol, item.kind.tint)
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func tile(_ symbol: String, _ tint: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .medium))
            .foregroundStyle(selected ? .white : tint)
            .frame(width: size, height: size)
            .background(selected ? Color.white.opacity(0.2) : tint.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: size * 0.22))
    }
}

extension Date {
    /// Like Mail: "14:05" today, then "Yesterday", the weekday this week, "8 Oct", and "8 Oct 2025" for older years.
    var listLabel: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) { return formatted(date: .omitted, time: .shortened) }
        if calendar.isDateInYesterday(self) { return String(localized: "Yesterday") }
        if let days = calendar.dateComponents([.day], from: self, to: .now).day, days < 7 {
            return formatted(.dateTime.weekday(.wide))
        }
        if calendar.isDate(self, equalTo: .now, toGranularity: .year) { return formatted(.dateTime.day().month(.abbreviated)) }
        return formatted(.dateTime.day().month(.abbreviated).year())
    }
}

/// One clip in a list. `selected` is used where the list draws its own highlight (the Quick Paste panel).
struct ClipRow: View {
    let item: ClipItem
    var shortcutIndex: Int?
    var selected = false
    /// Position in a paste-in-order selection, shown as a numbered badge.
    var pickOrder: Int?
    /// Off when the list is already filtered to one app, so every row doesn't repeat its name.
    var showSource = true

    var body: some View {
        HStack(spacing: 10) {
            ClipThumbnail(item: item, size: 30, selected: selected)
            VStack(alignment: .leading, spacing: 2) {
                if let name = item.name {
                    Text(name).fontWeight(.semibold).lineLimit(1)
                } else {
                    Text(item.rowTitle).lineLimit(1).truncationMode(.tail)
                }
                HStack(spacing: 4) {
                    if item.pinned { Image(systemName: "pin.fill").foregroundStyle(selected ? .white : .orange) }
                    if item.isSecret { Image(systemName: "lock.fill") }
                    Text(subtitle)
                }
                .font(.caption)
                .foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
            }
            Spacer(minLength: 0)
            if let pickOrder {
                Text("\(pickOrder)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(selected ? Color.accentColor : .white)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(Circle().fill(selected ? Color.white : .accentColor))
            } else if let shortcutIndex, shortcutIndex < 9 {
                Text("⌘\(shortcutIndex + 1)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.tertiary))
            }
        }
        .foregroundStyle(selected ? .white : .primary)
        .accessibilityElement(children: .combine) // one readable element per row, not an empty group
    }

    private var subtitle: String {
        var parts = [item.name.map { _ in item.rowTitle }, showSource ? item.sourceName : nil, item.date.listLabel]
        if let expires = item.expiresAt, !item.pinned, expires != .distantFuture {
            parts.append(String(localized: "deleted \(expires.formatted(.relative(presentation: .named)))"))
        }
        return parts.compactMap { $0 }.joined(separator: " · ")
    }
}

extension ClipItem {
    /// One line for lists and menus. Secrets are masked; only the start of long text is looked at.
    var rowTitle: String {
        if isSecret { return String(localized: "•••••••• Secret") }
        var start = title.prefix(600).trimmingCharacters(in: .whitespacesAndNewlines)
        if kind == .link { // the domain is what you recognize; the scheme is noise
            for prefix in ["https://", "http://", "www."] where start.lowercased().hasPrefix(prefix) { start.removeFirst(prefix.count) }
        }
        let collapsed = start.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ⏎ ")
            .replacingOccurrences(of: "[ \t]{2,}", with: " ", options: .regularExpression) // indentation and tab runs from code
        return String(collapsed.prefix(300))
    }
}

/// Selectable clip text. AppKit's text view, because SwiftUI's selectable Text froze the app for
/// seconds on long clips, and Quick Paste renders the newest clip the moment it opens.
private struct PreviewText: NSViewRepresentable {
    let text: String
    let font: NSFont

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        if let textView = scrollView.documentView as? NSTextView {
            textView.isEditable = false
            textView.drawsBackground = false
            textView.textContainerInset = NSSize(width: 11, height: 16) // lines up with the footer's 14pt margin
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView,
              textView.string != text || textView.font != font else { return }
        textView.string = text
        textView.font = font
        textView.textColor = .labelColor
        textView.scroll(.zero)
    }
}

/// Full preview of a clip, with its metadata in a footer.
struct ClipPreview: View {
    let item: ClipItem
    @Environment(HistoryStore.self) private var store
    /// Secrets stay blurred until the pointer is over them or "Show" is chosen (⇧⌘R, or Tab to the button).
    @State private var hovering = false
    @State private var shown = false
    private var revealed: Bool { hovering || shown }

    var body: some View {
        VStack(spacing: 0) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
                .task(id: item.id) { store.recognizeTextIfNeeded(item) }
                .onChange(of: item.id) { _, _ in shown = false } // never carry a revealed secret over to the next one
            Divider()
            HStack(spacing: 6) {
                Label(item.kind.label, systemImage: item.kind.symbol).foregroundStyle(item.kind.tint)
                ForEach(details, id: \.self) { Text("·"); Text($0) }
                Spacer()
                if item.isSecret {
                    // In the footer, so it never covers the secret's text.
                    Button(shown ? "Hide Secret" : "Show Secret") { shown.toggle() }
                        .keyboardShortcut("r", modifiers: [.command, .shift])
                        .help(shown ? "Hide the secret (⇧⌘R)" : "Show the secret (⇧⌘R)")
                        .controlSize(.small)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .text, .link:
            if item.isSecret { // SwiftUI Text only here: the blur doesn't apply to an AppKit view, and secrets are short
                ScrollView {
                    Text(item.text ?? "")
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(16)
                        .blur(radius: revealed ? 0 : 8)
                        .accessibilityHidden(!revealed)
                }
                .overlay {
                    if !revealed {
                        Label("Point here to show the secret", systemImage: "eye.slash")
                            .font(.callout).foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
                .onHover { hovering = $0 }
            } else {
                PreviewText(text: item.text ?? "", font: previewFont)
            }
        case .image:
            if let url = store.imageURL(for: item), let image = ImageCache.shared.thumbnail(url, maxPixels: 1600) {
                let points = ImageCache.pixelSize(url) ?? image.size // never scaled up past its own size
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: points.width, maxHeight: points.height)
                    .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                    .padding(20)
            } else {
                ContentUnavailableView("Image Missing", systemImage: "photo.badge.exclamationmark")
            }
        case .files:
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(item.filePaths ?? [], id: \.self) { path in
                        HStack(spacing: 10) {
                            Image(nsImage: AppIcons.fileIcon(path)).resizable().frame(width: 32, height: 32)
                            VStack(alignment: .leading, spacing: 1) {
                                Text((path as NSString).lastPathComponent).lineLimit(1)
                                Text((path as NSString).deletingLastPathComponent)
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            if !FileManager.default.fileExists(atPath: path) {
                                Text("Missing").font(.caption).foregroundStyle(.red)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(16)
            }
        }
    }

    private var previewFont: NSFont {
        if looksLikeCode {
            return .monospacedSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: .regular)
        }
        return .preferredFont(forTextStyle: isShort ? .title2 : .body)
    }

    /// A word or a line (a version number, a name): shown large instead of lost in an empty pane.
    private var isShort: Bool {
        guard let text = item.text else { return false }
        return text.count <= 120 && !text.contains("\n")
    }

    private var looksLikeCode: Bool {
        guard item.kind == .text, let text = item.text else { return false }
        let markers = ["{", "}", ";", "=>", "->", "</", "\t", "  "]
        return markers.filter { text.contains($0) }.count >= 2
    }

    private var details: [String] {
        var parts: [String] = []
        if let source = item.sourceName { parts.append(source) }
        parts.append(item.date.formatted(date: .abbreviated, time: .shortened))
        switch item.kind {
        case .text, .link:
            let text = item.text ?? ""
            parts.append(String(localized: "\(text.count) characters"))
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false).count
            if lines > 1 { parts.append(String(localized: "\(lines) lines")) }
        case .image:
            if let url = store.imageURL(for: item), let size = ImageCache.pixelSize(url) {
                parts.append("\(Int(size.width)) × \(Int(size.height))")
            }
        case .files:
            let count = item.filePaths?.count ?? 0
            parts.append(String(localized: "\(count) files"))
        }
        return parts
    }
}

@MainActor
enum AppIcons {
    private static var icons: [String: NSImage?] = [:]
    private static var names: [String: String] = [:]

    static func icon(for bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let cached = icons[bundleID] { return cached } // a remembered nil too: failed lookups are the slow ones
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        let icon = url.map { rowSized(NSWorkspace.shared.icon(forFile: $0.path)) }
        icons[bundleID] = icon
        return icon
    }

    /// System icons hold every size up to 1024px, and drawing those at row size stalls scrolling.
    /// One small bitmap, enough for the largest place an icon shows (32pt on Retina).
    private static func rowSized(_ icon: NSImage) -> NSImage {
        let pixels = 64
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return icon }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        let small = NSImage(size: NSSize(width: 32, height: 32))
        small.addRepresentation(bitmap)
        return small
    }

    private static var helpers: [String: Bool] = [:]

    /// Apple's background agents (notifications, the login window, password prompts) live directly in
    /// /System/Library/CoreServices, like Finder. They aren't apps you work in, so the Sources list skips them.
    static func isSystemHelper(_ bundleID: String) -> Bool {
        if let cached = helpers[bundleID] { return cached }
        let folder = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)?.deletingLastPathComponent().path
        let helper = folder == "/System/Library/CoreServices" && bundleID != "com.apple.finder"
        helpers[bundleID] = helper
        return helper
    }

    private static let fileIcons = NSCache<NSString, NSImage>()

    static func fileIcon(_ path: String) -> NSImage {
        if let cached = fileIcons.object(forKey: path as NSString) { return cached }
        let icon = rowSized(NSWorkspace.shared.icon(forFile: path))
        fileIcons.setObject(icon, forKey: path as NSString)
        return icon
    }

    static func name(for bundleID: String) -> String? {
        if let cached = names[bundleID] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        names[bundleID] = name
        return name
    }
}

/// Downscaled images, so lists and previews never decode a full-size screenshot on the main thread.
@MainActor
final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSString, NSImage>()

    func thumbnail(_ url: URL, maxPixels: Int = 120) -> NSImage? {
        let key = "\(maxPixels):\(url.path)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixels,
              ] as CFDictionary) else { return nil }
        let image = NSImage(cgImage: cgImage, size: .zero)
        cache.setObject(image, forKey: key)
        return image
    }

    /// Width and height in pixels, read from the file's header without decoding it.
    nonisolated static func pixelSize(_ url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return CGSize(width: width, height: height)
    }
}

/// A file Quick Look can show for this clip. Text is written to a temporary file; secrets never are.
@MainActor
func quickLookURL(for item: ClipItem, in store: HistoryStore) -> URL? {
    switch item.kind {
    case .image:
        return store.imageURL(for: item)
    case .files:
        return item.filePaths?.first { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    case .text, .link:
        guard !item.isSecret, let text = item.text else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ClipStash-QuickLook", isDirectory: true)
        let url = dir.appendingPathComponent(String((item.name ?? item.rowTitle).prefix(40))
            .replacingOccurrences(of: "/", with: "-") + ".txt")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            log.error("Couldn't write Quick Look file: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
