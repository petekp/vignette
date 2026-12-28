import Foundation
import ImageIO

/// Codes a command can end with: `[<cmd>] error <code> <detail>`. The vocabulary is fixed so an
/// agent can match on it.
enum CommandError: String, CaseIterable {
    case unknownCommand = "unknown-command"
    case missingFile = "missing-file"
    case outsideWatchFolder = "outside-watch-folder"
    case notEnoughFiles = "not-enough-files"
    case unreadableImage = "unreadable-image"
    case debugDisabled = "debug-disabled"
    case noAppleOriginal = "no-apple-original"
    case writeFailed = "write-failed"
    case unsupportedType = "unsupported-type"
    case invalidMarks = "invalid-marks"
    case noAgent = "no-agent"
    case sendFailed = "send-failed"
    /// An agent's reply was not taken. The detail names which ReplyProtocol.Refusal it was, and
    /// the receipt the helper reads carries the same word.
    case replyRefused = "reply-refused"
    /// Live ink is turned off in settings.json (`liveInk`).
    case liveInkOff = "live-ink-off"
    /// `points=` is missing, or is not `x,y` pairs of finite numbers joined by `;`.
    case invalidPoints = "invalid-points"
    /// `live-ink-ask` found no pin to ask about.
    case liveInkNotAsked = "live-ink-not-asked"
    /// `section=` names no section of the `[state]` report.
    case unknownSection = "unknown-section"
    /// `unsend` found no send of that screenshot in its grace and no queued line to take out.
    case nothingToUnsend = "nothing-to-unsend"
    /// `show-session` named no live ink note card sent this launch, or found nowhere its session runs.
    case noSessionToShow = "no-session-to-show"
    /// `show` named more files than the corner's column keeps (`recentCount`).
    case tooManyFiles = "too-many-files"
    /// The watch folder can't be read: macOS refused it, it isn't there, or opening it fails. The
    /// detail says which.
    case unreadableFolder = "unreadable-folder"
    /// `pins=` did not parse, or names a pin the screenshot does not hold, or more pins than it has room for.
    case invalidPins = "invalid-pins"
    /// `decision=` names no decision the push wrote, or one that does not fit the push's marks.
    case invalidDecision = "invalid-decision"
}

/// Holds the commands that arrive before launch has wired what they run on, until `open()`.
@MainActor
final class LaunchGate {
    private var held: [(_ waited: Bool) -> Void] = []
    private var isOpen = false

    /// Runs `command` now when the gate is open, and holds it otherwise. `waited` says which.
    func run(_ command: @escaping (_ waited: Bool) -> Void) {
        guard isOpen else { held.append(command); return }
        command(false)
    }

    /// Runs the held commands in arrival order. One that arrives while they run goes behind them.
    func open() {
        while !held.isEmpty { held.removeFirst()(true) }
        isOpen = true
    }
}

/// A `vignette://<name>?file=…&file=…` URL, decoded once.
struct CommandRequest: Equatable {
    let name: String
    let files: [URL]
    /// `tag=` from the query, echoed in the `[state]` line and in `show`'s `ok` line, so a script can
    /// find its own answer.
    let tag: String?
    /// `annotate` in the query: `add` opens the image in the annotator instead of showing its thumbnail.
    let annotate: Bool
    /// `agent=` from the query: which agent is pushing the image. Empty when the parameter carried
    /// no name, which still marks the card; nil when it was not given at all.
    let agent: String?
    /// `session=` from the query, as given: the agent session `add` or `show` comes from, which
    /// `Agent.pushOrigin` reads as a session of the client `agent=` names, or the one `live-ink-ask`
    /// sends to.
    var session: String? = nil
    /// `marks=` from the query, as given: a path to a JSON file, or the JSON itself. See `AgentMark.parse`.
    let marks: String?
    /// `pins=` from the query, as given: a path to a JSON file, or the JSON itself. See `AgentPin.parse`.
    var pins: String? = nil
    /// `decision=` from the query: the id of a push whose decision `PushCommand` wrote, which the card asks.
    var decision: String? = nil
    /// `title=` and `description=` from the query, as given: what the pushing agent says the image
    /// shows. `AgentTitle.validated` reads them.
    var title: String? = nil
    var description: String? = nil
    /// `from=` from the query, read as a form encodes it: the name of the agent session pushing or
    /// showing the image, which the card says ("From vignette"). `Agent.cleanSender` reads it.
    var from: String? = nil
    /// `root=` from the query: the one directory `install-skill` writes into instead of the agent
    /// directories. Needs `debug`, so a live check points it at a scratch directory.
    let root: URL?
    /// `clear=` from the query: which screenshot request `requests` closes, or `all`.
    let clear: String?
    /// `points=` from the query, as given: a stroke for `live-ink-stroke`. See `Commands.points`.
    var points: String? = nil
    /// `message=` from the query, read as a form encodes it: what `live-ink-ask` asks, as the note's
    /// words, or the line `show` puts under its notice's headline.
    var message: String? = nil
    /// `section=` from the query: the one section `state` reports beside `app`.
    var section: String? = nil
}

/// The URL command surface: what exists, how a URL parses, and which files a command may touch.
/// Dispatch lives in AppDelegate. Every command but `state`, whose answer is its `[state]` line, ends with one
/// `[<cmd>] ok …` or `[<cmd>] error …` line.
enum Commands {
    struct Fixed {
        let name: String
        let summary: String
        var needsDebug = false
    }

    /// Commands that are not actions on screenshots. Actions come from `Config.actions`.
    static let fixed: [Fixed] = [
        Fixed(name: "help", summary: "list every command and action in the log"),
        Fixed(name: "state", summary: "dump app state to the log; &section=<name> reports only that section and app"),
        Fixed(name: "last", summary: "show the thumbnail for the newest screenshot"),
        Fixed(name: "add", summary: "copy an image from anywhere into the watch folder and show its thumbnail; &annotate opens it in the annotator instead; &agent=<name> marks the card as an agent's; &session=<id> names the session it came from, with agent=claude, codex or antigravity, and Reply on the card goes back to it; &marks=<json file> draws on it, as marks the user can edit; &pins=<json file> leaves comments on it, as pins the user can edit, or answers on its pins; &decision=<id> asks the question the skill's push --decision wrote for it, which the annotator shows beside the image; &title=<text> and &description=<text> say what it shows, above the image in the annotator (at most \(AgentTitle.maxTitle) and \(AgentTitle.maxDescription) characters); &from=<name> is the name of the session pushing it, which the card's tab says (at most \(Agent.maxSenderLength) characters; without it, Vignette looks up the name of the session that session= names); ignores copyOnCapture and annotateOnCapture"),
        Fixed(name: "show", summary: "point the user at screenshots already in the watch folder: brings each file=<path> to the corner, in the order named, and marks its card as shown by &agent=<name>; &session=<id> is the session showing them, where Send on the card starts; &from=<name> is that session's name, which the notice says (at most \(Agent.maxSenderLength) characters; without it, Vignette looks up the name of the session that session= names); &message=<text> is one line under the notice (at most \(Shown.messageLimit) characters); &marks=<json file> draws on the first file and &pins=<json file> leaves comments on it or answers on its pins, joining its drawing as one undo step as add's do; at most recentCount files"),
        Fixed(name: "recent", summary: "toggle the recent stack"),
        Fixed(name: "dismiss", summary: "close the thumbnail or the stack"),
        Fixed(name: "cancel", summary: "close the annotator without copying, as Esc would"),
        Fixed(name: "settings", summary: "open the Settings window"),
        Fixed(name: "install-skill", summary: "install the Vignette plugin, which carries the agent skill, into Claude Code, Codex and Antigravity; &root=<dir> installs into that one config folder, named .claude, .codex or .gemini/config (needs \"debug\": true)"),
        Fixed(name: "reply", summary: "an agent's reply to a screenshot request: \(Identity.urlScheme)://reply?file=<attempt envelope>; the bundled reply helper writes that envelope and waits for the receipt Vignette writes back"),
        Fixed(name: "comments", summary: "write the pins and comments of one file=<path> to a new JSON file, with each comment's id, writer, time and the sends that carried it, and the card's last send message; answers with the file's path and changes nothing"),
        Fixed(name: "requests", summary: "list the open screenshot requests; &clear=<id or all> stops one taking replies, cancels its unpublished imports, and removes the files Vignette owns"),
        Fixed(name: "restore-apple-defaults", summary: "put Apple's screencapture defaults back to what Vignette first recorded"),
        Fixed(name: "live-ink-clear", summary: "take every live ink mark off the screen"),
        Fixed(name: "live-ink-ask", summary: "put &message=<words> on the live ink pin whose comment field is open, or the newest unsent one, and send as Cmd+Return in the field does: every unsent pin with words goes, and the pins without words are removed. Without words, or with no unsent pin, it asks again about the pins asked about last. The answer is drawn on the screen and logged as [live-ink] lines. &session=<id> sends the picture to that agent session instead, as picking it in the note's target does", needsDebug: true),
        Fixed(name: "live-ink-stroke", summary: "press, drag and let go as if by hand, with the live ink chord held: &points=x,y;x,y;… in global top-left points, the [state] convention; one point places a pin or opens the one there, more draw an area from the first to the last", needsDebug: true),
        Fixed(name: "live-ink-chord-down", summary: "hold the live ink chord down as if by hand: the pointer becomes the Comment cursor and listening starts", needsDebug: true),
        Fixed(name: "live-ink-chord-up", summary: "let go of the live ink chord as if by hand: the pins and the comment field stay", needsDebug: true),
        Fixed(name: "tweaks", summary: "toggle the live UI tweaks panel", needsDebug: true),
        Fixed(name: "check-lab", summary: "open the Check Lab, for tuning the check on copied and sent cards: the coin, its light, its spin and its bloom", needsDebug: true),
        Fixed(name: "intro-lab", summary: "open the Intro Lab, for tuning how setup's window goes into the menu bar icon", needsDebug: true),
        Fixed(name: "setup-lab", summary: "open the Setup Lab, which runs setup as a new person sees it, under permissions, folders and agents it simulates; closing setup there records nothing", needsDebug: true),
    ]

    /// URLComponents decodes each query value once; `open` does not encode again, so nothing else may.
    static func parse(_ url: URL) -> CommandRequest {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let files = items.filter { $0.name == "file" }.compactMap(\.value)
            .map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
        let annotate = items.first { $0.name == "annotate" }.map { !["0", "false"].contains($0.value ?? "") } ?? false
        return CommandRequest(name: url.host ?? "", files: files,
                              tag: items.first { $0.name == "tag" }?.value, annotate: annotate,
                              agent: Agent.clean(items.first { $0.name == "agent" }.map { $0.value ?? "" }),
                              session: items.first { $0.name == "session" }?.value,
                              marks: items.first { $0.name == "marks" }?.value,
                              pins: items.first { $0.name == "pins" }?.value,
                              decision: items.first { $0.name == "decision" }?.value,
                              title: text("title", in: url),
                              description: text("description", in: url),
                              from: text("from", in: url),
                              root: items.first { $0.name == "root" }?.value.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) },
                              clear: items.first { $0.name == "clear" }?.value,
                              points: items.first { $0.name == "points" }?.value,
                              message: text("message", in: url),
                              section: items.first { $0.name == "section" }?.value)
    }

    /// A text parameter read as a form encodes it, `+` for a space: Python's `urlencode` and other
    /// form encoders write a space as `+`, and a literal plus as `%2B`, which stays a plus.
    private static func text(_ name: String, in url: URL) -> String? {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQueryItems ?? []
        guard let raw = items.first(where: { $0.name == name })?.value else { return nil }
        return raw.replacingOccurrences(of: "+", with: " ").removingPercentEncoding
    }

    /// `points=` as a stroke: `x,y` pairs joined by `;`. Nil when it holds none, or any pair is not
    /// two finite numbers.
    static func points(_ text: String) -> [CGPoint]? {
        let pairs = text.split(separator: ";", omittingEmptySubsequences: true)
        guard !pairs.isEmpty else { return nil }
        var points: [CGPoint] = []
        for pair in pairs {
            let parts = pair.split(separator: ",", omittingEmptySubsequences: false).map { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard parts.count == 2, let x = parts[0], let y = parts[1], x.isFinite, y.isFinite else { return nil }
            points.append(CGPoint(x: x, y: y))
        }
        return points
    }

    /// Where `add` copies `source` inside `folder`: its own name, or the name with a counter when
    /// that is taken (`x.png`, `x 2.png`, `x 3.png`), so a push never overwrites a screenshot.
    static func destination(for source: URL, in folder: URL, exists: (URL) -> Bool) -> URL {
        let base = source.deletingPathExtension().lastPathComponent
        let ext = source.pathExtension
        var candidate = folder.appendingPathComponent(source.lastPathComponent)
        var n = 2
        while exists(candidate) {
            candidate = folder.appendingPathComponent("\(base) \(n)").appendingPathExtension(ext)
            n += 1
        }
        return candidate
    }

    static func isKnown(_ name: String) -> Bool {
        fixed.contains { $0.name == name } || Config.action(id: name) != nil
    }

    static func needsDebug(_ name: String) -> Bool {
        fixed.first { $0.name == name }?.needsDebug ?? false
    }

    /// nil when a command may act on `file`. Both paths are compared after resolving symlinks, so a
    /// folder reached through a link still counts as inside. `debug` lifts the restriction.
    static func policyError(for file: URL, watchFolder: URL, debug: Bool) -> CommandError? {
        if debug { return nil }
        var folder = realPath(watchFolder)
        if !folder.hasSuffix("/") { folder += "/" }
        return realPath(file).hasPrefix(folder) ? nil : .outsideWatchFolder
    }

    /// `realpath` of the longest existing prefix, with the rest appended, so a file that does not
    /// exist yet is still placed by the real location of its folder. (`resolvingSymlinksInPath`
    /// leaves a path alone when any component is missing.)
    static func realPath(_ url: URL) -> String {
        var path = url.standardizedFileURL.path
        var rest: [String] = []
        while path != "/" {
            if let real = realpath(path, nil) {
                var resolved = String(cString: real)
                free(real)
                for component in rest.reversed() { resolved = (resolved as NSString).appendingPathComponent(component) }
                return resolved
            }
            rest.append((path as NSString).lastPathComponent)
            path = (path as NSString).deletingLastPathComponent
        }
        return url.standardizedFileURL.path
    }

    /// True when ImageIO can open the file as an image; false for a missing or undecodable file.
    static func isReadableImage(_ url: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return false }
        return CGImageSourceGetType(source) != nil && CGImageSourceGetCount(source) > 0
    }

    /// One line per command, for `vignette://help`.
    static func helpLines() -> [String] {
        let commands = fixed.map { "\($0.name): \($0.summary)\($0.needsDebug ? " (needs \"debug\": true in settings.json)" : "")" }
        let actions = Config.actions.map { action -> String in
            var line = "\(action.id): \(action.label); \(Identity.urlScheme)://\(action.id)?file=<path>&file=<path>, the newest file it applies to when no file is given"
            if let help = action.help { line += "; \(help)" }
            if action.minimumCount > 1 { line += "; needs \(action.minimumCount) files" }
            if !action.kinds.contains(.recording) { line += "; screenshots only" }
            else if !action.kinds.contains(.image) { line += "; recordings only" }
            return line
        }
        return commands + actions
    }

    static func ok(_ command: String, _ detail: String = "") {
        Log.write(detail.isEmpty ? "[\(command)] ok" : "[\(command)] ok \(detail)")
    }

    static func error(_ command: String, _ code: CommandError, _ detail: String) {
        Log.write("[\(command)] error \(code.rawValue) \(detail)")
    }
}
