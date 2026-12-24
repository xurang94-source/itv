#if os(macOS)
import SwiftUI
import TVCore

/// Customizable single-key playback shortcuts for the macOS video player window.
enum MacShortcutAction: String, CaseIterable, Identifiable, Sendable {
    /// Toggle play and pause.
    case togglePlayback
    /// Jump backward 10 seconds.
    case skipBack
    /// Jump forward 10 seconds.
    case skipForward
    /// Decrease playback speed by one menu step.
    case speedDown
    /// Increase playback speed by one menu step.
    case speedUp
    /// Reset playback speed to 1×.
    case speedReset
    /// Step backward one video frame.
    case frameBack
    /// Step forward one video frame.
    case frameForward
    /// Mark A or B point for A-B segment looping.
    case toggleABLoop
    /// Clear active A-B loop points.
    case clearABLoop
    /// Show or hide the Liquid Glass video picture adjustment panel.
    case togglePictureAdjust
    /// Capture the current video frame to Pictures.
    case captureFrame
    /// Toggle full screen playback.
    case toggleFullScreen
    /// Toggle audio mute.
    case toggleMute

    var id: String { rawValue }

    /// Localized title displayed in Settings and the ⌘/ shortcut sheet.
    var title: String {
        switch self {
        case .togglePlayback: L10n.text("Play / Pause")
        case .skipBack: L10n.text("Back 10 Seconds")
        case .skipForward: L10n.text("Forward 10 Seconds")
        case .speedDown: L10n.text("Decrease Speed")
        case .speedUp: L10n.text("Increase Speed")
        case .speedReset: L10n.text("Reset Playback Speed (1×)")
        case .frameBack: L10n.text("Previous Frame")
        case .frameForward: L10n.text("Next Frame")
        case .toggleABLoop: L10n.text("Set A-B Loop Point")
        case .clearABLoop: L10n.text("Clear A-B Loop")
        case .togglePictureAdjust: L10n.text("Picture Adjustments")
        case .captureFrame: L10n.text("Save Frame")
        case .toggleFullScreen: L10n.text("Toggle Full Screen")
        case .toggleMute: L10n.text("Mute")
        }
    }

    /// Default lowercased key binding (`"space"` represents the space bar).
    var defaultKey: String {
        switch self {
        case .togglePlayback: Self.spaceToken
        case .skipBack: "j"
        case .skipForward: "l"
        case .speedDown: "["
        case .speedUp: "]"
        case .speedReset: "0"
        case .frameBack: ","
        case .frameForward: "."
        case .toggleABLoop: "a"
        case .clearABLoop: "x"
        case .togglePictureAdjust: "e"
        case .captureFrame: "s"
        case .toggleFullScreen: "f"
        case .toggleMute: "m"
        }
    }

    /// Canonical token stored for the space bar.
    static let spaceToken = "space"
}

/// Persistent store managing customizable macOS video player keyboard shortcuts.
@MainActor @Observable final class MacShortcutStore {
    /// Shared app-wide shortcut configuration store.
    static let shared = MacShortcutStore()
    /// UserDefaults key storing `[MacShortcutAction.rawValue: keyToken]`.
    private static let storageKey = "mac.customPlayerShortcuts"

    /// Active mapping from action raw value to normalized single-key token.
    private(set) var bindings: [String: String]

    private init() {
        let saved = UserDefaults.standard.dictionary(forKey: Self.storageKey) as? [String: String] ?? [:]
        bindings = saved
    }

    /// Returns the active normalized key token for `action`.
    func key(for action: MacShortcutAction) -> String {
        bindings[action.rawValue] ?? action.defaultKey
    }

    /// Returns a human-readable badge string for display in menus and cheatsheets.
    func displayKey(for action: MacShortcutAction) -> String {
        let token = key(for: action)
        return token == MacShortcutAction.spaceToken ? "Space" : token.uppercased()
    }

    /// Resolves a key-down character or keyCode into the matching custom player action, if any.
    func action(forKeyCode keyCode: UInt16, character: String?) -> MacShortcutAction? {
        let token: String?
        if keyCode == Self.spaceKeyCode {
            token = MacShortcutAction.spaceToken
        } else if let character, character.count == 1 {
            token = character.lowercased()
        } else {
            token = nil
        }
        guard let token else { return nil }
        return MacShortcutAction.allCases.first { key(for: $0) == token }
    }

    /// Updates `action` to use `rawInput`, rejecting empty or colliding keys by clearing the previous owner.
    @discardableResult
    func update(_ action: MacShortcutAction, to rawInput: String) -> Bool {
        let normalized = Self.normalize(rawInput)
        guard let normalized else { return false }
        for other in MacShortcutAction.allCases where other != action && key(for: other) == normalized {
            // Avoid duplicate bindings by swapping the conflicting action back to the replaced key.
            bindings[other.rawValue] = key(for: action)
        }
        if normalized == action.defaultKey {
            bindings.removeValue(forKey: action.rawValue)
        } else {
            bindings[action.rawValue] = normalized
        }
        persist()
        return true
    }

    /// Restores every player shortcut to its built-in default key.
    func resetAll() {
        bindings.removeAll()
        UserDefaults.standard.removeObject(forKey: Self.storageKey)
    }

    /// Key code for the macOS space bar.
    private static let spaceKeyCode: UInt16 = 49

    /// Normalizes user text input into a single lowercased character or `"space"`.
    private static func normalize(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .newlines)
        if trimmed == " " || trimmed.lowercased() == MacShortcutAction.spaceToken {
            return MacShortcutAction.spaceToken
        }
        let compact = trimmed.trimmingCharacters(in: .whitespaces).lowercased()
        guard compact.count == 1 else { return nil }
        return compact
    }

    private func persist() {
        if bindings.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.storageKey)
        } else {
            UserDefaults.standard.set(bindings, forKey: Self.storageKey)
        }
    }
}

/// Settings page allowing macOS users to customize or reset player keyboard shortcuts.
struct MacShortcutsSettingsView: View {
    @State private var shortcuts = MacShortcutStore.shared

    var body: some View {
        SettingsPage(title: L10n.text("Keyboard Shortcuts"), symbol: "keyboard", glassCards: true) {
            SettingsGroup(
                title: L10n.text("Video Player"),
                footer: L10n.text("Type a single character or \"space\" to customize a key. Arrow keys, ⇧←/⇧→, Esc, and ⇧⌘S remain available.")
            ) {
                ForEach(MacShortcutAction.allCases) { action in
                    MacShortcutRow(action: action, store: shortcuts)
                }
            }
            SettingsGroup {
                SettingsActionRow(symbol: "arrow.counterclockwise", tint: .orange, title: L10n.text("Reset Shortcuts to Defaults")) {
                    shortcuts.resetAll()
                }
            }
        }
    }
}

/// Single editable shortcut row inside `MacShortcutsSettingsView`.
private struct MacShortcutRow: View {
    let action: MacShortcutAction
    let store: MacShortcutStore
    @State private var draft = ""

    /// Fixed width for the compact glass keycap editor.
    private static let fieldWidth: CGFloat = 76

    var body: some View {
        LabeledContent {
            TextField("", text: $draft)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .frame(width: Self.fieldWidth, height: 26)
                .glassSurface(.regular, in: Capsule())
                .onAppear { draft = store.displayKey(for: action) }
                .onChange(of: store.displayKey(for: action)) { _, updated in
                    if draft != updated { draft = updated }
                }
                .onSubmit {
                    if !store.update(action, to: draft) {
                        draft = store.displayKey(for: action)
                    } else {
                        draft = store.displayKey(for: action)
                    }
                }
        } label: {
            Text(action.title)
        }
    }
}
#endif
