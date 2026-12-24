import AppKit

// MARK: The person's pins in a packet and on a card

extension LivePacket {
    /// The pins `marks` carry, as a drawing of a capture of `frame` at `scale` pixels a point holds them:
    /// in its pixels, cut to it, with the numbers they show on the screen, and their words as one comment.
    static func drawingPins(_ marks: [Mark], in frame: CGRect, scale: CGFloat) -> [Pin] {
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - frame.minX) * scale, y: (p.y - frame.minY) * scale) }
        return marks.compactMap { mark in
            guard let pin = mark.livePin, mark.askedExtent()?.intersects(frame) == true else { return nil }
            let place: Pin.Place
            switch pin.place {
            case .point(let tip): place = .point(point(tip))
            case .area(let area, let tip):
                let shown = area.intersection(frame)
                place = .area(CGRect(origin: point(shown.origin), size: CGSize(width: shown.width * scale, height: shown.height * scale)), tip: tip)
            }
            return Pin(id: mark.id, number: pin.number, place: place,
                       comments: pin.words.isEmpty ? [] : [Pin.Comment(text: pin.words, at: Date())])
        }
    }

    /// Draws the pins of `marks` as a rendering of a drawing shows them, on a capture of `frame` at
    /// `scale` pixels a point. `context` is in global top-left points.
    static func drawPins(_ marks: [Mark], in context: CGContext, frame: CGRect, scale: CGFloat, style: TextStyle, markStyle: MarkStyle) {
        let pixels = PixelSize(width: Int((frame.width * scale).rounded()), height: Int((frame.height * scale).rounded()))
        let drawing = Drawing(key: "", pixels: pixels, pointScale: scale, marks: [], pins: drawingPins(marks, in: frame, scale: scale))
        context.saveGState()
        context.translateBy(x: frame.minX, y: frame.minY)
        context.scaleBy(x: 1 / scale, y: 1 / scale)
        drawing.drawRenderedPins(in: context, style: style, markStyle: markStyle)
        context.restoreGState()
    }

    /// Of `ink`, the pins a message names: every new one, since its words go nowhere else, and each
    /// earlier one a picture shows.
    func named(in ink: [Mark], new: Set<Mark.ID>) -> [Mark] {
        ink.filter { mark in
            new.contains(mark.id) || isPlaced(mark) || alone.contains { $0.outside.contains(mark.id) }
        }
    }

    /// Whether `mark` has a place in the main picture: inside its frame, and not on a panel it leaves out.
    private func isPlaced(_ mark: Mark) -> Bool {
        mark.askedExtent()?.intersects(frame) == true && !onPanels.contains(mark.id)
    }

    /// One item of a message's `pins`. A pin with no place in the main picture
    /// has only its words, and one on no window sent alone either is `unseen`.
    func pinItem(_ mark: Mark, _ pin: LivePin, new: Bool) -> [String: Any] {
        var item: [String: Any] = ["n": pin.number, "new": new, "words": pin.words]
        guard isPlaced(mark) else {
            if !alone.contains(where: { $0.ink.contains(mark.id) }) { item["unseen"] = true }
            return item
        }
        switch pin.place {
        case .point(let tip): item["at"] = thousandths(of: tip)
        case .area(let area, _): item["box"] = thousandths(of: area.intersection(frame))
        }
        return item
    }

    /// Whether the main picture shows the place `mark` is on: it has one there, and no window in front
    /// covers it.
    func shows(_ mark: Mark) -> Bool {
        isPlaced(mark) && !alone.contains { $0.covered.contains(mark.id) }
    }

    /// The message a session is sent with `pins`, ahead of the words of those its picture shows, which
    /// `Pin.lineWords` adds: where they were placed, then each pin the picture leaves out, with its window
    /// and its words.
    func sessionLine(pins: [Mark]) -> String {
        let leftOut = pins.filter { !shows($0) }.compactMap { mark in mark.livePin.map { (mark.id, $0) } }
            .sorted { $0.1.number < $1.1.number }
            .map { id, pin in
                let window = alone.first { $0.ink.contains(id) }.map { Self.windowWords(app: $0.app, title: $0.title) } ?? ""
                return " The picture does not show pin \(pin.number)\(window.isEmpty ? "" : ", on \(window)"): \(Pin.ended(pin.words.asOneLine))"
            }
        return "Pinned with Vignette's live ink on \(placeWords)." + leftOut.joined()
    }
}
