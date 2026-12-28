import SwiftUI

/// Setup's page for live ink's permissions, after Use Live Ink, with Codex's sign-in where only
/// Codex can answer. Where the Accessibility permission is optional, it is a row of its own at the end. Each is asked for from its own button, and the agent's light points at the
/// next one. Once Screen Recording is allowed, its row's button raises macOS's window picker
/// question, and the row is done once that is answered.
struct LiveInkSetupPage: View {
    let guide: SetupInkGuide
    let seen: SetupConditions
    /// Where the Allow buttons go: macOS or the Setup Lab.
    let callbacks: SetupWindowController.Callbacks
    /// Opens the page about what the optional permission adds.
    let readExtras: () -> Void
    @ObservedObject var responders: ResponderStatus
    @State private var askedScreenRecording = SetupModel.returnsToLiveInkSetup
    @SetupSetting(\.data.liveInkChordChoice) private var chord
    @SetupSetting(\.data.ui) private var ui
    private let accessibilityStep = SetupInkGuide.Step.accessibility
    private let recording = SetupInkGuide.Step.screenRecording

    private var isOptional: Bool { seen.accessibility.isOptional }
    private var screenRecording: Bool { seen.screenRecording }
    private var pickerQuestion: PickerQuestion.Status { seen.pickerQuestion }
    private var waitsForPickerQuestion: Bool { screenRecording && pickerQuestion != .answered }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 6) {
                Text("Set Up Live Ink").font(.title).bold()
                Text(isOptional ? "The first permission is enough." : "macOS asks for two permissions.").foregroundStyle(.secondary)
            }
            .screenSpot(SetupInkGuide.header, in: guide.spots)
            .modifier(LiveInkSetupTop(status: responders, hasExtras: isOptional))
            Form {
                Section {
                    if !isOptional {
                        PermissionRow(symbol: "hand.tap", title: seen.accessibility.name, reason: "So you can comment while holding \(chord.glyphs).",
                                      status: seen.needsAccessibility ? .ask : .granted, isDefault: seen.needsAccessibility,
                                      spot: (guide.spots, accessibilityStep.button, accessibilityStep.words)) {
                            callbacks.askAccessibility()
                        }
                        .screenSpot(accessibilityStep.row, in: guide.spots)
                    }
                    PermissionRow(symbol: "rectangle.dashed.badge.record", title: "Screen Recording",
                                  reason: waitsForPickerQuestion ? SetupInkCopy.pickerQuestionReason
                                      : SetupInkCopy.screenRecordingReason(agent: responders.namedAgent),
                                  status: seen.screenRecordingSetUp ? .granted : .ask,
                                  isDefault: !seen.needsAccessibility && !seen.screenRecordingSetUp, busy: pickerQuestion == .waiting,
                                  button: askedScreenRecording && !screenRecording ? "Open Settings…" : "Allow…",
                                  spot: (guide.spots, recording.button, recording.words)) {
                        guard !screenRecording else { return callbacks.askPickerQuestion() }
                        if askedScreenRecording { callbacks.openScreenRecordingSettings() } else { callbacks.askScreenRecording() }
                        askedScreenRecording = true
                        callbacks.askedForScreenRecording()
                    }
                    .screenSpot(recording.row, in: guide.spots)
                }
                CodexSetupSection(status: responders, spots: guide.spots, permissionsDone: !seen.needsAccessibility && seen.screenRecordingSetUp)
                LiveInkSetupFooter(status: responders, spots: guide.spots, seen: seen, ui: ui)
                if isOptional { Section("Optional") { extrasRow.screenSpot(SetupInkGuide.extrasRow, in: guide.spots) } }
            }
            .formStyle(.grouped).scrollDisabled(true).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .inkStage(guide.stage)
        .whileShown {} stop: { guide.leave() }
    }

    @ViewBuilder private var extrasRow: some View {
        let name = seen.accessibility.name
        switch seen.grant {
        case .none:
            PermissionRow(symbol: "lock.fill", title: name, reason: AccessibilityExtras.worksWithout, status: .ask, button: "What It Adds…", allow: readExtras)
        case .someApps:
            PermissionRow(symbol: "lock.fill", title: name, reason: AccessibilityExtras.onlySomeApps, status: .refused, button: "What It Adds…", allow: readExtras)
        case .whole:
            PermissionRow(symbol: "lock.fill", title: name, reason: "\(Identity.name) has the whole permission.", status: .granted) {}
        }
    }
}
