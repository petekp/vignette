import SwiftUI

/// Setup's page about the Accessibility permission where it is optional: what it adds, and Allow….
/// What It Adds… on live ink's permissions page opens it.
struct SetupExtrasPage: View {
    let accessibility: AccessibilityPermission
    let grant: AccessibilityPermission.Grant
    @ObservedObject var responders: ResponderStatus
    let ask: () -> Void
    @SetupSetting(\.data.recentHotkey) private var hotkey
    @SetupSetting(\.data.liveInkChordChoice) private var chord

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 6) {
                Text("What this permission adds").font(.title).bold()
                Text("Your shortcut and your comments work without it.").foregroundStyle(.secondary)
            }
            .padding(.top, 14)
            VStack(alignment: .leading, spacing: 9) {
                ForEach(AccessibilityExtras(shortcut: hotkey, pair: chord, agent: responders.namedAgent).list) { extra in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(extra.title).fontWeight(.semibold)
                        Text(extra.without).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 28)
            SetupPage.form {
                Section { row } footer: {
                    if grant != .whole {
                        Text(AccessibilityExtras.warning).font(.caption).foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.top, -10)
        }
    }

    @ViewBuilder private var row: some View {
        switch grant {
        case .none:
            PermissionRow(symbol: "lock.fill", title: accessibility.name, reason: "You can remove it later in System Settings.", status: .ask, allow: ask)
        case .someApps:
            PermissionRow(symbol: "lock.fill", title: accessibility.name, reason: AccessibilityExtras.onlySomeApps, status: .refused,
                          isDefault: true, button: "Show Steps…", allow: ask)
        case .whole:
            PermissionRow(symbol: "lock.fill", title: accessibility.name, reason: "\(Identity.name) has the whole permission.", status: .granted) {}
        }
    }
}
