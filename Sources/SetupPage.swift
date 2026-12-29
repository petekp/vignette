import AppKit
import SwiftUI

/// One of setup's pages, laid out from the top of the room above the buttons.
@MainActor
struct SetupPage: View {
    let shows: SetupModel.Page
    @ObservedObject var model: SetupModel

    init(shows: SetupModel.Page, model: SetupModel) {
        self.shows = shows
        self.model = model
    }

    var body: some View {
        page(shows).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private func page(_ page: SetupModel.Page) -> some View {
        switch page {
        case .welcome: welcome
        case .shortcut: SetupShortcutPage(model: model)
        case .liveInk: LiveInkPage(responders: model.callbacks.responders)
        case .liveInkSetup:
            LiveInkSetupPage(guide: model.inkGuide, seen: model.seen, callbacks: model.callbacks, readExtras: model.readExtras,
                             responders: model.callbacks.responders)
        case .extras:
            SetupExtrasPage(accessibility: model.seen.accessibility, grant: model.seen.grant, responders: model.callbacks.responders,
                            ask: model.callbacks.askAccessibility)
        case .agents: agents
        }
    }

    // MARK: Pages

    private var welcome: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
                .padding(.top, 44)
                .accessibilityHidden(true)
            Self.heading("Welcome to \(Identity.name)",
                         "Take screenshots with ⌘⇧3, 4 or 5, as before. Vignette keeps the recent ones one shortcut away, ready to draw on.")
            Self.form {
                if let area = model.seen.protectedArea {
                    Section { Self.folderRow(area, model: model) }
                }
                Section { Toggle("Open at login", isOn: $model.launchAtLogin) }
            }
        }
    }

    /// A permission, not a choice of folder: the folder is macOS's, and the row is here only
    /// because macOS protects it. So it says why Vignette needs it.
    @ViewBuilder static func folderRow(_ area: String, model: SetupModel) -> some View {
        let reason = "macOS saves your screenshots there."
        switch model.seen.folder {
        case .ask, .waiting:
            PermissionRow(symbol: "folder", title: "Vignette needs access to \(area)", reason: reason, status: .ask,
                          isDefault: true, busy: model.seen.folder == .waiting) { model.askFolder() }
        case .refused:
            PermissionRow(symbol: "folder", title: "Vignette doesn't have access to \(area)", reason: reason,
                          status: .refused, isDefault: true, allow: model.callbacks.openFolderSettings)
        case .granted:
            PermissionRow(symbol: "folder", title: "Vignette has access to \(area)", status: .granted) {}
        }
    }

    // MARK: Pieces

    static func heading(_ title: String, _ text: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.title).bold()
            Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 400)
        }
    }

    static func form<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        Form { content() }.formStyle(.grouped).scrollDisabled(true).fixedSize(horizontal: false, vertical: true)
    }
}
