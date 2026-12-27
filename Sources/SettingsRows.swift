import AppKit
import SwiftUI

/// Where screenshots are saved, as macOS's own ⌘⇧5 Options menu offers it: the folder in use, the
/// Desktop and Documents, and Other…. The choice is macOS's save location too.
@MainActor
struct SaveToPicker: View {
    @ObservedObject private var settings = Settings.shared
    private static let desktop = "~/Desktop"
    private static let documents = "~/Documents"
    private static let other = "other"

    var body: some View {
        Picker("Save to", selection: choice) {
            if !isCommon(settings.data.screenshotsFolder) {
                item(settings.data.screenshotsFolder).tag(settings.data.screenshotsFolder)
            }
            item(SaveToPicker.desktop).tag(SaveToPicker.desktop)
            item(SaveToPicker.documents).tag(SaveToPicker.documents)
            Divider()
            Text("Other…").tag(SaveToPicker.other)
        }
    }

    private func isCommon(_ path: String) -> Bool {
        [SaveToPicker.desktop, SaveToPicker.documents].contains { AppleScreencapture.samePath($0, path) }
    }

    private func item(_ path: String) -> some View {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 16, height: 16)
        return Label { Text(FileManager.default.displayName(atPath: url.path)) } icon: { Image(nsImage: icon) }
    }

    private var choice: Binding<String> {
        Binding(get: {
            let current = settings.data.screenshotsFolder
            return [SaveToPicker.desktop, SaveToPicker.documents].first { AppleScreencapture.samePath($0, current) } ?? current
        }, set: { picked in
            // The panel runs its own modal loop, so it opens after the menu's pick has been handled.
            if picked == SaveToPicker.other { DispatchQueue.main.async { chooseFolder() } } else { settings.update { $0.screenshotsFolder = picked } }
        })
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.directoryURL = settings.data.folderURL
        guard panel.runModal() == .OK, let url = panel.url else { return }
        settings.update { $0.screenshotsFolder = (url.standardizedFileURL.path as NSString).abbreviatingWithTildeInPath }
    }
}

/// Shown while ⌘⇧5's Options send captures to the Clipboard, Mail or Preview, where no file
/// reaches the folder. The button asks macOS to save them as files again.
struct CaptureTargetRow: View {
    /// ⌘⇧5's Save to (`AppleScreencapture.target`).
    let target: String
    var isDefault = false
    let saveToFolder: () -> Void

    var body: some View {
        PermissionRow(symbol: "folder", title: "macOS sends screenshots to \(AppleScreencapture.targetName(target))",
                      reason: "Vignette shows only screenshots saved to a folder.", status: .refused,
                      isDefault: isDefault, button: "Save to Folder", allow: saveToFolder)
    }
}

/// The shortcut: a pop-up of double taps, then Key Combination…, which shows a recorder labelled
/// Keys. Shared by the Settings window's General tab and the setup window, which say different
/// things about Accessibility below it, so the permission row is not part of this. Each says what
/// the shortcut does in its own place: Settings under the box, setup under its page's heading.
@MainActor
struct ShortcutSetting: View {
    @ObservedObject private var settings = Settings.shared
    /// Set by picking Key Combination…: the ellipsis promised a question, so the recorder that
    /// appears starts listening.
    @State private var recordNow = false
    @State private var refusal: String?

    static let doubleTaps = ["double-rshift", "double-lshift", "double-rcmd", "double-ropt"]
    private static let combination = "combination"

    /// What the shortcut does. With a double tap, "hold it" leaves open which press to hold.
    static func caption(doubleTap: Bool) -> String {
        "Shows your recent screenshots. " + (doubleTap ? "Hold the second tap to draw on the newest one." : "Hold it to draw on the newest one.")
    }

    var body: some View {
        Picker("Shortcut", selection: choice) {
            ForEach(options, id: \.self) { value in
                Text(ShortcutSetting.title(of: value)).tag(value)
            }
            Divider()
            Text(settings.data.usesDoubleTap ? "Key Combination…" : "Key Combination").tag(ShortcutSetting.combination)
        }
        if !settings.data.usesDoubleTap {
            LabeledContent("Keys") {
                VStack(alignment: .trailing, spacing: 4) {
                    ShortcutRecorder(text: HotKeySpec.parse(settings.data.recentHotkey)?.glyphs ?? settings.data.recentHotkey,
                                     recordNow: recordNow, onRefusal: { refusal = $0 }) { shortcut in
                        settings.update { $0.recentHotkey = shortcut }
                    }
                    .frame(width: 150, height: 24)
                    // An AppKit view has no text baseline, so the row would line the label up with its
                    // bottom edge. This is where the text it draws sits.
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                    if let refusal {
                        Text(refusal).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    /// The double taps offered, and the one in the file when settings.json names another.
    private var options: [String] {
        guard let current = currentDoubleTap, !ShortcutSetting.doubleTaps.contains(current) else { return ShortcutSetting.doubleTaps }
        return ShortcutSetting.doubleTaps + [current]
    }

    /// The file's double tap, written the one way the pop-up's tags are.
    private var currentDoubleTap: String? {
        guard case let .doubleTap(code)? = HotKeySpec.parse(settings.data.recentHotkey) else { return nil }
        return HotKeySpec.doubleTapText(forKeyCode: code)
    }

    static func title(of value: String) -> String {
        guard let key = HotKeySpec.parse(value)?.doubleTapKey else { return value }
        return "Press \(key.label) Twice"
    }

    /// Picking Key Combination… writes a working combination straight away, so the setting is never
    /// a choice the file does not hold.
    private var choice: Binding<String> {
        Binding(get: { currentDoubleTap ?? ShortcutSetting.combination },
                set: { value in
                    if value == ShortcutSetting.combination {
                        guard settings.data.usesDoubleTap else { return }
                        recordNow = true
                        settings.update { $0.recentHotkey = SettingsData.defaultKeyCombination }
                    } else {
                        recordNow = false
                        settings.update { $0.recentHotkey = value }
                    }
                })
    }
}
