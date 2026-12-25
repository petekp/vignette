import AppKit

// MARK: - Checking pins from a file

extension Pin {
    /// A pin as a drawing file holds it: one item of its `pins` list. Throws the one thing wrong with
    /// it, in the words of `MarkProblem`.
    init(validating raw: Any) throws {
        guard let item = raw as? [String: Any] else { throw MarkProblem("not an object") }
        let fields = MarkFields(item: item, unit: .px)
        guard let rawID = item["id"] as? String, let id = UUID(uuidString: rawID) else { throw MarkProblem("id must be a UUID") }
        guard let number = DrawingJSON.wholeNumber(item["number"]), number >= 1 else {
            throw MarkProblem("number must be a whole number from 1")
        }
        let origin = CGPoint(x: try fields.number("x"), y: try fields.number("y"))
        let place: Place
        if item["w"] == nil && item["h"] == nil {
            place = .point(origin)
        } else {
            guard let corner = item["corner"] == nil ? .topLeft : (item["corner"] as? String).flatMap(Corner.init(rawValue:)) else {
                throw MarkProblem("corner must be \(Corner.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            place = .area(CGRect(origin: origin, size: CGSize(width: try fields.size("w"), height: try fields.size("h"))), tip: corner)
        }
        guard let list = item["comments"] as? [Any], !list.isEmpty else { throw MarkProblem("comments must be a list of at least one") }
        var comments: [Comment] = []
        for (index, raw) in list.enumerated() {
            do {
                comments.append(try Comment(validating: raw, standIn: Comment.standInID(pin: id, index: index), taken: Set(comments.map(\.id))))
            } catch {
                throw MarkProblem("comment \(index + 1): \(error)")
            }
        }
        self.init(id: id, number: number, place: place, comments: comments, resolved: Resolution.isWritten(item["resolved"]) ? item["resolved"].map(Resolution.init(reading:)) : nil)
    }

    /// This pin inside `image`: a point stopped at the image's edge, and an area moved in where it fits
    /// and cut to the image where it does not, as a rectangle is. Nil when the area is left with no size.
    func placed(in image: PixelSize) -> Pin? {
        var placed = self
        switch place {
        case .point(let point):
            placed.place = .point(CGPoint(x: min(max(point.x, 0), CGFloat(image.width)), y: min(max(point.y, 0), CGFloat(image.height))))
        case .area(let frame, let corner):
            guard case .rectangle(let inside)? = Mark(geometry: .rectangle(frame)).placed(in: image, pointScale: 1, style: .standard)?.geometry else {
                return nil
            }
            placed.place = .area(inside, tip: corner)
        }
        return placed
    }

    /// The pins of a file's `pins` list, checked, placed inside `image` and put in number order, and its `nextPin` raised past
    /// every number kept. A pin that fails, repeats the number or the `id` of one kept before it, or
    /// comes after `maxCount` are kept, is dropped; `note` hears what happened to each pin dropped or
    /// moved, and to a `nextPin` that is not a whole number from 1, as "dropped pin=2" and why.
    static func read(_ list: [Any], nextPin raw: Any?, in image: PixelSize,
                     note: (_ what: String, _ why: String) -> Void) -> (pins: [Pin], nextPin: Int) {
        var pins: [Pin] = []
        for (index, item) in list.enumerated() {
            let name = "pin=\(index + 1)"
            do {
                let pin = try Pin(validating: item)
                guard pins.count < maxCount else { throw MarkProblem("a screenshot holds at most \(maxCount) pins") }
                guard !pins.contains(where: { $0.number == pin.number }) else { throw MarkProblem("number \(pin.number) is taken") }
                guard !pins.contains(where: { $0.id == pin.id }) else { throw MarkProblem("its id is taken") }
                guard let placed = pin.placed(in: image) else { throw MarkProblem("nothing of it fits inside the image") }
                if placed != pin { note("moved \(name)", "it did not fit where it was") }
                pins.append(placed)
            } catch {
                note("dropped \(name)", "\(error)")
            }
        }
        let stored = writtenNextPin(raw)
        if raw != nil, stored == nil { note("dropped nextPin", "it must be a whole number from 1") }
        return (pins.sorted { $0.number < $1.number }, max(stored ?? 1, (pins.map(\.number).max() ?? 0) + 1))
    }

    /// The `nextPin` a file holds, as written: nil when it has none, or none that is a whole number from 1.
    static func writtenNextPin(_ raw: Any?) -> Int? {
        DrawingJSON.wholeNumber(raw).flatMap { $0 >= 1 ? $0 : nil }
    }
}

extension Pin.Resolution {
    /// Whether a pin's `resolved` in a file says it is resolved: any value but none and JSON's null.
    static func isWritten(_ raw: Any?) -> Bool { raw != nil && !(raw is NSNull) }

    /// A pin's `resolved` object from a file. Any value marks the pin resolved; a field in it that does not
    /// read is left out rather than reopening the pin.
    init(reading raw: Any) {
        let item = raw as? [String: Any] ?? [:]
        let fields = MarkFields(item: item, unit: .px)
        self.init(agent: (try? fields.flag("agent")) ?? false, agentName: (try? fields.agentName()) ?? nil, at: Pin.Comment.time(item["at"]))
    }
}

extension Pin.Comment {
    /// One item of a pin's `comments` list, with id `standIn` when it has none or one in `taken`.
    /// Throws the one thing wrong with it.
    init(validating raw: Any, standIn: UUID, taken: Set<UUID> = []) throws {
        guard let item = raw as? [String: Any] else { throw MarkProblem("not an object") }
        let fields = MarkFields(item: item, unit: .px)
        // An id, a time or a session that does not read is left out rather than costing the comment its words.
        let agentName = try fields.agentName()
        var session: AgentAddress?
        if let client = AgentClient(rawValue: (agentName ?? "").lowercased()), let id = Agent.cleanSession(item["session"] as? String) {
            session = AgentAddress(client: client, id: id)
        }
        let written = (item["id"] as? String).flatMap(UUID.init(uuidString:)).flatMap { taken.contains($0) ? nil : $0 }
        self.init(id: written ?? standIn, text: try fields.text(), agent: try fields.flag("agent"), agentName: agentName, session: session,
                  sessionName: item["sessionName"] as? String, at: Pin.Comment.time(item["at"]))
    }
}
