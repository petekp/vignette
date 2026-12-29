import Foundation

/// Live ink's words for setup's pages and the Settings window.
enum SetupInkCopy {
    /// What leaves the Mac when you ask, for the agents that can answer.
    static func costNote(claude: Bool, codex: Bool, seen: SetupConditions) -> String {
        let with = !seen.accessibility.isOptional ? "its title and URL"
            : seen.grant == .whole ? "its title and the address of its page or file" : "its title"
        let question = seen.accessibility.isOptional ? "Each question" : "An ask"
        return switch (claude, codex) {
        case (true, true):
            "When you ask, Claude or Codex sees a picture of each window you comment on, with \(with). \(question) to Claude costs about one to four cents. One to Codex counts toward your ChatGPT plan's usage limit."
        case (false, true):
            "When you ask, Codex sees a picture of each window you comment on, with \(with), through your ChatGPT account. \(question) counts toward your plan's usage limit."
        default:
            "When you ask, Claude sees a picture of each window you comment on, with \(with), through your own Claude Code. \(question) costs about one to four cents."
        }
    }

    /// Setup's live ink page, after the line about holding the keys, when an agent can answer: the one that
    /// will (`ResponderStatus.askLine`).
    static func askLine(agent: AgentClient) -> String {
        "Then ask \(name(agent)) about it, or send it to a Claude Code, Codex or Antigravity session."
    }

    /// Why setup asks for Screen Recording, naming the agent that will answer (`ResponderStatus.namedAgent`).
    static func screenRecordingReason(agent: AgentClient) -> String {
        "So \(name(agent)) can see \(windowSeen)."
    }

    private static var windowSeen: String {
        AccessibilityPermission.current.isOptional ? "the window where you click" : "the window under your pin"
    }

    /// macOS asks to quit and reopen an app it has just let record the screen, since the grant
    /// reaches only a new process.
    static let reopenNote = "Once you allow Screen Recording, macOS asks to quit and reopen \(Identity.name). Setup opens again on this page."

    /// Screen Recording's reason once it is allowed, until macOS's window picker question is answered.
    static let pickerQuestionReason = "macOS has one more question about the screen."

    /// Under the permissions while macOS's window picker question is unanswered.
    static func pickerQuestionNote(agent: AgentClient) -> String {
        "macOS asks this question the first time \(Identity.name) looks at the screen. Allow lets \(name(agent)) see \(windowSeen)."
    }

    /// Why live ink asks for each permission, in the Live Ink tab.
    @MainActor static var liveInkAccessibilityReason: String {
        "Lets Vignette notice \(Settings.shared.data.liveInkChordChoice.glyphs) held down in any app."
    }
    static let liveInkSpeechReason = "Lets Vignette hear what you say while you comment. The words are made on this Mac."
    static let liveInkScreenRecordingReason = "Lets Vignette see the window under your pin when you ask about it. macOS may ask you to reopen Vignette after you allow it."

    /// The one-time offer to an install that finished setup before live ink had a page, naming the
    /// agent that will answer (`ResponderStatus.namedAgent`).
    static func offer(pair: String, agent: AgentClient) -> String {
        "Try Live Ink. Holding \(pair) lets you pin comments on any app and ask \(name(agent)) about them."
    }

    /// What a note calls `agent`.
    private static func name(_ agent: AgentClient) -> String { LiveNotePopover.Responder.able(agent).name }
}
