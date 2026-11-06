import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

enum Prefs {
    static let historyLimitKey = "historyLimit"
    static let ignoredAppsKey = "ignoredApps"
    static let showInDockKey = "showInDock"
    static let hotKeyKey = "hotKey"
    static let autoPasteKey = "autoPaste"
    static let secretLifetimeKey = "secretLifetime"
    static let accessHintShownKey = "accessHintShown"
    static let menuSizeKey = "menuSize"

    /// Password managers are ignored out of the box; most also mark their copies as concealed.
    /// Names for the default password managers, so the list reads "1Password", not a bundle ID,
    /// even when the app isn't installed.
    static let knownAppNames = [
        "com.apple.keychainaccess": "Keychain Access", "com.apple.Passwords": "Passwords",
        "com.1password.1password": "1Password", "com.agilebits.onepassword7": "1Password 7",
        "com.bitwarden.desktop": "Bitwarden", "com.lastpass.LastPass": "LastPass",
    ]

    static let defaultIgnoredApps = [
        "com.apple.keychainaccess", "com.apple.Passwords", "com.1password.1password",
        "com.agilebits.onepassword7", "com.bitwarden.desktop", "com.lastpass.LastPass",
    ]

    /// Unpinned items to keep; 0 means unlimited.
    static var historyLimit: Int { UserDefaults.standard.object(forKey: historyLimitKey) as? Int ?? 1000 }

    static var ignoredApps: [String] {
        get { UserDefaults.standard.stringArray(forKey: ignoredAppsKey) ?? defaultIgnoredApps }
        set { UserDefaults.standard.set(newValue, forKey: ignoredAppsKey) }
    }

    static var showInDock: Bool { UserDefaults.standard.object(forKey: showInDockKey) as? Bool ?? true }
    static var autoPaste: Bool { UserDefaults.standard.object(forKey: autoPasteKey) as? Bool ?? true }
    /// Seconds before a clip that looks like a secret is deleted; 0 keeps it (still hidden in lists).
    static var secretLifetime: Int { UserDefaults.standard.object(forKey: secretLifetimeKey) as? Int ?? 600 }
    /// The "copied, press ⌘V or allow pasting" hint has been shown once.
    static var accessHintShown: Bool {
        get { UserDefaults.standard.bool(forKey: accessHintShownKey) }
        set { UserDefaults.standard.set(newValue, forKey: accessHintShownKey) }
    }
    static var hotKey: HotKeyPreset {
        UserDefaults.standard.string(forKey: hotKeyKey).flatMap(HotKeyPreset.init(rawValue:)) ?? .shiftCommandV
    }
}

/// How much the menu bar menu shows: one choice for both its height (clips) and width (title length).
enum MenuSize: String, CaseIterable, Identifiable {
    case compact, standard, large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: return String(localized: "Compact (5 clips)")
        case .standard: return String(localized: "Standard (10 clips)")
        case .large: return String(localized: "Large (15 clips)")
        }
    }

    /// Recent clips shown, and at most as many pinned ones.
    var clipCount: Int {
        switch self {
        case .compact: return 5
        case .standard: return 10
        case .large: return 15
        }
    }

    /// Characters per title: a menu is as wide as its longest item.
    var titleLength: Int {
        switch self {
        case .compact: return 30
        case .standard: return 40
        case .large: return 55
        }
    }
}

enum HotKeyPreset: String, CaseIterable, Identifiable {
    case shiftCommandV, optionCommandV, controlCommandV, controlOptionV, commandSemicolon

    var id: String { rawValue }

    var display: String {
        switch self {
        case .shiftCommandV: return "⇧⌘V"
        case .optionCommandV: return "⌥⌘V"
        case .controlCommandV: return "⌃⌘V"
        case .controlOptionV: return "⌃⌥V"
        case .commandSemicolon: return "⌘;"
        }
    }

    var keyCode: Int { self == .commandSemicolon ? kVK_ANSI_Semicolon : kVK_ANSI_V }

    /// The same shortcut for menus, so they show it in the standard place.
    var keyEquivalent: KeyEquivalent { self == .commandSemicolon ? ";" : "v" }

    var eventModifiers: SwiftUI.EventModifiers {
        switch self {
        case .shiftCommandV: return [.command, .shift]
        case .optionCommandV: return [.command, .option]
        case .controlCommandV: return [.command, .control]
        case .controlOptionV: return [.control, .option]
        case .commandSemicolon: return .command
        }
    }

    var modifiers: Int {
        switch self {
        case .shiftCommandV: return cmdKey | shiftKey
        case .optionCommandV: return cmdKey | optionKey
        case .controlCommandV: return cmdKey | controlKey
        case .controlOptionV: return controlKey | optionKey
        case .commandSemicolon: return cmdKey
        }
    }
}

struct SettingsView: View {
    @Bindable var store: HistoryStore

    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
            HistorySettings(store: store)
                .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
            PrivacySettings(store: store)
                .tabItem { Label("Privacy", systemImage: "hand.raised") }
        }
        .frame(width: 520)
    }
}

private struct GeneralSettings: View {
    @AppStorage(Prefs.showInDockKey) private var showInDock = true
    @AppStorage(Prefs.hotKeyKey) private var hotKey = HotKeyPreset.shiftCommandV
    @AppStorage(Prefs.autoPasteKey) private var autoPaste = true
    @AppStorage(Prefs.menuSizeKey) private var menuSize = MenuSize.compact
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var isTrusted = Paster.isTrusted
    private let status = AppStatus.shared

    var body: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
                Toggle("Show in Dock while a window is open", isOn: $showInDock)
                    .onChange(of: showInDock) { _, _ in DockIcon.shared.update() }
            }

            Section {
                Picker("Quick Paste shortcut", selection: $hotKey) {
                    ForEach(HotKeyPreset.allCases) { Text($0.display).tag($0) }
                }
                if let conflict = status.hotKeyConflict {
                    Label("\(conflict.display) is already used by another app. Choose a different shortcut.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Toggle("Paste into the active app after choosing an item", isOn: $autoPaste)
                LabeledContent("Accessibility access") {
                    if isTrusted {
                        Label("Granted", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Grant Access…") { Paster.requestTrust() }
                    }
                }
                // Checked when you come back from System Settings, instead of polling every second.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    isTrusted = Paster.isTrusted
                }
            } header: {
                Text("Quick Paste")
            } footer: {
                Text("Pasting for you needs Accessibility access. Without it, the item is copied and you press ⌘V yourself.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Picker("Menu size", selection: $menuSize) {
                    ForEach(MenuSize.allCases) { Text($0.title).tag($0) }
                }
            } header: {
                Text("Menu Bar")
            } footer: {
                Text("How many recent and pinned clips the menu bar menu lists. Everything else is in Quick Paste.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

private struct HistorySettings: View {
    @Bindable var store: HistoryStore
    @AppStorage(Prefs.historyLimitKey) private var historyLimit = 1000
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section {
                Picker("Keep up to", selection: $historyLimit) {
                    Text("100 items").tag(100)
                    Text("500 items").tag(500)
                    Text("1,000 items").tag(1000)
                    Text("5,000 items").tag(5000)
                    Text("Unlimited").tag(0)
                }
                .onChange(of: historyLimit) { _, _ in store.trim() }
                let pinned = store.items.filter(\.pinned).count
                LabeledContent("Items", value: pinned == 0 ? store.items.count.formatted()
                                                           : String(localized: "\(store.items.count) (\(pinned) pinned)"))
                LabeledContent("Disk usage", value: ByteCountFormatter.string(fromByteCount: Int64(store.storageBytes),
                                                                              countStyle: .file))
            } footer: {
                Text("Pinned items are never removed automatically.").font(.caption).foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([store.imagesDir.deletingLastPathComponent()]) }
                    Spacer()
                    Button("Clear History…", role: .destructive) { confirmClear = true }
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .confirmationDialog("Clear clipboard history?", isPresented: $confirmClear) {
            Button("Clear History", role: .destructive) { store.clearUnpinned() }
        } message: {
            Text("Everything except pinned items will be deleted. This can't be undone.")
        }
    }
}

private struct PrivacySettings: View {
    @Bindable var store: HistoryStore
    @AppStorage(Prefs.secretLifetimeKey) private var secretLifetime = 600
    @State private var ignored = Prefs.ignoredApps
    @State private var selection: String?

    var body: some View {
        Form {
            Section {
                Toggle("Pause capturing", isOn: $store.isPaused)
            } footer: {
                Text("While paused, nothing you copy is saved. Also in the menu bar menu (⌥⌘P).")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Picker("Delete secrets after", selection: $secretLifetime) {
                    Text("1 minute").tag(60)
                    Text("10 minutes").tag(600)
                    Text("1 hour").tag(3600)
                    Text("Never").tag(0)
                }
            } footer: {
                Text("API keys, one-time codes and card numbers that apps don't mark as concealed are hidden in the list and deleted after this time. Pin one to keep it.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                List(selection: $selection) {
                    ForEach(ignored, id: \.self) { bundleID in
                        HStack(spacing: 8) {
                            if let icon = AppIcons.icon(for: bundleID) {
                                Image(nsImage: icon).resizable().frame(width: 18, height: 18)
                            } else {
                                Image(systemName: "app.dashed").frame(width: 18, height: 18)
                            }
                            let installed = AppIcons.name(for: bundleID)
                            Text(installed ?? Prefs.knownAppNames[bundleID] ?? bundleID)
                                .foregroundStyle(installed == nil ? .secondary : .primary)
                            Spacer()
                            if installed == nil {
                                Text("Not installed").font(.caption).foregroundStyle(.tertiary)
                            }
                        }
                        .tag(bundleID)
                    }
                }
                .frame(height: 170)
                HStack(spacing: 6) {
                    Button { addApp() } label: { Image(systemName: "plus") }
                        .help("Add an app…").accessibilityLabel("Add an app")
                    Button { remove() } label: { Image(systemName: "minus") }
                        .help("Remove the selected app").accessibilityLabel("Remove the selected app")
                        .disabled(selection == nil)
                    Spacer()
                    Button("Restore Defaults") { save(Prefs.defaultIgnoredApps) }
                }
                .buttonStyle(.borderless)
            } header: {
                Text("Ignore copies from these apps")
            } footer: {
                Text("Items that apps mark as concealed, such as passwords from password managers, are never saved, whether or not the app is listed here.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        panel.prompt = "Ignore"
        guard panel.runModal() == .OK else { return }
        let ids = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        save(ignored + ids.filter { !ignored.contains($0) })
    }

    private func remove() {
        guard let selection else { return }
        save(ignored.filter { $0 != selection })
        self.selection = nil
    }

    private func save(_ list: [String]) {
        ignored = list
        Prefs.ignoredApps = list
    }
}
