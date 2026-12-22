import AppKit

struct PinLiveComments: Equatable {
    var shown: [UUID: CommentDeliveries.Shown] = [:]
    /// The agent an `@` in a comment on this pin tags: nil with no session the comment would go to,
    /// where `@` is plain text.
    var agent: AgentClient?
    /// Whether the placeholder says what `@` does: on a draft pin with an `agent`. A shared pin's
    /// comments go as posted.
    var offersTag = false
    /// The agent whose turn, started by a comment on this pin, is running.
    var working: AgentClient?

    /// What a person calls the agent in these words.
    static func name(of client: AgentClient) -> String {
        switch client {
        case .claude: "Claude"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        }
    }
}

extension CommentDeliveries.Shown {
    var words: String? {
        let agent = PinLiveComments.name(of: client)
        switch state {
        case .sending: return "Sending to \(agent)"
        case .sent: return nil
        case .queued: return "Queued for \(agent)"
        case .uncertain: return "Not confirmed"
        case .failed: return "Not sent"
        }
    }

    /// The reason said under the comment's words, for a line that did not go or that Codex still holds.
    var note: String? {
        switch state {
        case .sending, .sent: return nil
        case .queued, .uncertain, .failed: return reason
        }
    }

    /// Whether the note follows a clock: only while Codex holds the line, since the line will still go.
    var noteHasClock: Bool { state == .queued }
}

extension PinPopover {
    /// The row under the comments while the turn a comment started runs: the agent's avatar, the
    /// system's small spinner, and "Claude is working". The spinner stands still at `ui.motion` 0 and
    /// under Reduce Motion.
    static func workingRow(_ client: AgentClient, avatarSize: CGFloat, gap: CGFloat) -> NSView {
        let avatar = NSImageView()
        avatar.imageScaling = .scaleProportionallyUpOrDown
        avatar.wantsLayer = true
        avatar.layer?.cornerRadius = avatarSize / 2
        avatar.layer?.masksToBounds = true
        PinHoverCard.paint(avatar, as: .agent(client.rawValue))
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.isDisplayedWhenStopped = true
        if Settings.shared.motionScale > 0 { spinner.startAnimation(nil) }
        let words = NSTextField(labelWithString: "\(PinLiveComments.name(of: client)) is working")
        words.font = Settings.shared.data.ui.pinDetailFont
        words.textColor = Settings.shared.data.ui.pinDetailColor
        let row = NSStackView(views: [avatar, words, spinner])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = gap
        for view in [avatar, spinner] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalToConstant: avatarSize).isActive = true
            view.heightAnchor.constraint(equalToConstant: avatarSize).isActive = true
        }
        row.setAccessibilityElement(true)
        row.setAccessibilityRole(.staticText)
        row.setAccessibilityLabel(words.stringValue)
        return row
    }
}
