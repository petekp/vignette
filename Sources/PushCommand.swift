import Foundation

/// `push add --decision`: the skill's push script hands a push that asks a question to the app's
/// own binary, as `reply` does (ADR 0040). The binary checks the decision, puts it where the app
/// reads it, opens the `add` URL with its id, and waits for the app's receipt, so a refused
/// decision reaches the agent instead of a card that asks nothing.
enum PushCommand {
    static let usage = """
    usage: <Vignette binary> push --decision <json or file> --url <add URL>

    The skill's push script runs this for `push add --decision`. It prints one JSON line:
    {"status":"accepted"} with "cut" naming any text cut to its limit, exit 0;
    {"status":"refused","error":…} when Vignette refused the push, exit 2;
    {"status":"unconfirmed"} when Vignette wrote no receipt in time, exit 3;
    {"status":"error","error":…} when nothing was sent, exit 1.
    """

    /// Where the app reads a pushed decision and writes its receipt: `<data folder>/pushes/<id>/`.
    /// Derived from the id alone, so the URL that names a push cannot name a path.
    static func folder(of id: String, root: URL = Identity.applicationSupportURL.appendingPathComponent("pushes")) -> URL? {
        ReplyProtocol.isID(id) ? root.appendingPathComponent(id, isDirectory: true) : nil
    }

    /// What the app says of a push that carried a decision.
    struct Receipt: Codable, Equatable {
        let accepted: Bool
        var error: String? = nil
    }

    static func run(_ arguments: [String]) -> Never {
        var decisionValue: String?, urlValue: String?
        var rest = arguments[...]
        while let option = rest.popFirst() {
            switch option {
            case "-h", "--help": print(usage); exit(0)
            case "--decision": decisionValue = rest.popFirst()
            case "--url": urlValue = rest.popFirst()
            default: fail("\(option) is not an option of push")
            }
        }
        guard let decisionValue, let urlValue, let url = URLComponents(string: urlValue),
              url.scheme == Identity.urlScheme, url.host == "add" else {
            fail("push takes --decision and an add URL in this Vignette's scheme, \(Identity.urlScheme)://add")
        }
        let items = url.queryItems ?? []
        let marks: Int
        do {
            marks = try items.first { $0.name == "marks" }?.value.map { try AgentMark.parse($0).count } ?? 0
        } catch { fail("the marks: \(error)") }
        let parsed: (decision: Decision, cut: [String])
        do {
            parsed = try Decision.parse(AgentMark.json(decisionValue, of: "decision") ?? NSNull(), marks: marks)
        } catch { fail("the decision: \(error)") }

        let id = ReplyProtocol.newID()
        guard let folder = folder(of: id) else { fail("could not name the push") }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let json = try JSONSerialization.data(withJSONObject: parsed.decision.json, options: [.sortedKeys])
            try json.write(to: folder.appendingPathComponent("decision.json"), options: .atomic)
        } catch { fail("could not write the decision for Vignette: \(error.localizedDescription)") }

        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        // -a names this binary's own app, which staged the script, rather than whichever copy of
        // the bundle id LaunchServices registered last.
        // The URL goes as the script encoded it, with the id added.
        open.arguments = ["-g", "-a", Bundle.main.bundleURL.path, urlValue + "&decision=" + id]
        do { try open.run() } catch { fail("open could not hand the push to Vignette: \(error.localizedDescription)") }
        open.waitUntilExit()
        guard open.terminationStatus == 0 else {
            try? FileManager.default.removeItem(at: folder)
            fail("open could not hand the push to Vignette")
        }

        let receiptURL = folder.appendingPathComponent("receipt.json")
        let deadline = Date().addingTimeInterval(ReplyCommand.receiptTimeout)
        while Date() < deadline {
            if let data = try? Data(contentsOf: receiptURL), let receipt = try? JSONDecoder().decode(Receipt.self, from: data) {
                try? FileManager.default.removeItem(at: folder)
                if receipt.accepted {
                    emit(["status": "accepted", "decision": parsed.decision.id, "cut": parsed.cut.isEmpty ? nil : parsed.cut])
                    exit(0)
                }
                emit(["status": "refused", "error": receipt.error ?? "Vignette refused the push"])
                exit(2)
            }
            Thread.sleep(forTimeInterval: ReplyCommand.receiptPoll)
        }
        emit(["status": "unconfirmed", "detail": "Vignette wrote no receipt within \(Int(ReplyCommand.receiptTimeout)) s; the card may still appear"])
        exit(3)
    }

    private static func fail(_ message: String) -> Never {
        emit(["status": "error", "error": message])
        exit(1)
    }

    private static func emit(_ fields: KeyValuePairs<String, Any?>) {
        let object = Dictionary(uniqueKeysWithValues: fields.compactMap { key, value in value.map { (key, $0) } })
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
        print(String(decoding: data, as: UTF8.self))
    }

    // MARK: The app's side

    /// The decision a push named with `decision=<id>`, checked against the push's `marks` count, or
    /// the reason it cannot be read. The app's own check, since anything may open an `add` URL.
    static func pushedDecision(_ id: String, marks: Int, root: URL? = nil) -> Result<Decision, Decision.Problem> {
        let found = root.map { folder(of: id, root: $0) } ?? folder(of: id)
        guard let folder = found else { return .failure(.init("decision=\(id) is not a push id")) }
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("decision.json")),
              let json = try? JSONSerialization.jsonObject(with: data) else {
            return .failure(.init("no decision was written for push \(id)"))
        }
        do { return .success(try Decision.parse(json, marks: marks).decision) }
        catch let problem as Decision.Problem { return .failure(problem) }
        catch { return .failure(.init("\(error)")) }
    }

    /// How old a push's folder is before `answer` removes it, far longer than a push waits to be read.
    static let abandonedAfter: TimeInterval = 60 * 60

    /// Writes the app's answer for push `id`, which the waiting binary reads, and removes the folders
    /// of pushes whose binary stopped waiting before their answer came.
    static func answer(_ id: String, _ receipt: Receipt, root: URL? = nil, now: Date = Date()) {
        guard let folder = root.map({ folder(of: id, root: $0) }) ?? folder(of: id),
              let data = try? JSONEncoder().encode(receipt) else { return }
        do { try data.write(to: folder.appendingPathComponent("receipt.json"), options: .atomic) }
        catch { Log.write("[add] warning could not answer push \(id): \(error.localizedDescription)") }
        removeAbandoned(in: folder.deletingLastPathComponent(), now: now)
    }

    private static func removeAbandoned(in root: URL, now: Date) {
        let files = FileManager.default
        let folders = (try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for folder in folders where ReplyProtocol.isID(folder.lastPathComponent) {
            guard let changed = try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  now.timeIntervalSince(changed) > abandonedAfter else { continue }
            try? files.removeItem(at: folder)
        }
    }
}
