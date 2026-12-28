import SwiftUI

/// Setup's page for the recent stack's shortcut.
struct SetupShortcutPage: View {
    @ObservedObject var model: SetupModel
    @SetupSetting(\.data.recentHotkey) private var hotkey
    @SetupSetting(\.data.usesDoubleTap) private var usesDoubleTap
    @SetupSetting(\.motionScale) private var motion

    var body: some View {
        let spec = HotKeySpec.parse(hotkey)
        return VStack(spacing: 14) {
            KeyPicture(spec: spec, fires: model.fires, motion: motion).padding(.top, 60).padding(.bottom, 6)
            SetupPage.heading(shortcutHeading(spec), ShortcutSetting.caption(doubleTap: usesDoubleTap))
            SetupPage.form {
                Section {
                    ShortcutSetting()
                    status(spec)
                }
            }
        }
        .whileShown {} stop: { model.leftShortcut() }
    }

    private func shortcutHeading(_ spec: HotKeySpec?) -> String {
        spec?.instruction ?? "Press \(hotkey)"
    }

    /// One row that changes in place, rather than rows that come and go: the user is watching this
    /// spot for the answer. Only the symbol takes a colour, so the line never reads as a link.
    @ViewBuilder private func status(_ spec: HotKeySpec?) -> some View {
        if usesDoubleTap, model.seen.needsAccessibility {
            // A step to take, not a fault: nothing has gone wrong on a fresh install.
            PermissionRow(symbol: "lock.fill", title: model.seen.accessibility.needed,
                          reason: SettingsView.accessibilityReason, status: .ask, isDefault: true) { model.callbacks.askAccessibility() }
        } else if model.seen.folder != .granted {
            // Nothing can appear until Vignette can read the folder, so that comes before trying the keys.
            SetupPage.folderRow(model.seen.protectedArea ?? "your screenshots folder", model: model)
        } else if model.seen.saveTarget != "file" {
            // A capture made now would never reach the folder, so the try below would fail.
            CaptureTargetRow(target: model.seen.saveTarget, isDefault: true, saveToFolder: model.callbacks.saveToFolder)
        } else if !model.seen.hasScreenshots {
            // Ahead of `fired`: with nothing in the folder the shortcut opens nothing, so saying
            // it worked would be saying so about an empty corner.
            line("Take a screenshot with ⌘⇧4 first.", symbol: "camera", tint: .accentColor)
        } else if let said = model.banter.line {
            SetupBanterLine(line: said, bounce: motion > 0 ? model.banter.bounce : 0)
        } else if model.fires > 0 {
            // The stack has just come up beside this window, so the line points at it, then asks for
            // the hold, the half of the shortcut the caption describes and people miss.
            let hold = spec?.doubleTapKey != nil ? "holding the second tap" : "holding \(spec?.glyphs ?? hotkey)"
            line("There they are. Now try \(hold).", symbol: "checkmark.circle.fill", tint: .installed, bounce: model.fires)
        } else if let key = spec?.doubleTapKey {
            line("Try it now: tap \(key.label) twice.", symbol: "hand.tap", tint: .accentColor)
        } else {
            line("Try it now: press \(spec?.glyphs ?? hotkey).", symbol: "hand.tap", tint: .accentColor)
        }
    }

    private func line(_ text: String, symbol: String, tint: Color, bounce: Int = 0) -> some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: {
            Image(systemName: symbol).foregroundStyle(tint)
                .symbolEffect(.bounce, value: motion > 0 ? bounce : 0)
        }
    }
}
