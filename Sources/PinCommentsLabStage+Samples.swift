import AppKit

/// The lab's sample pins, and the picture and the labels they sit on.
extension CommentsLabStage {
    func makeSamples() {
        let now = Date()
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        func person(_ text: String, _ minutes: Double) -> Pin.Comment { Pin.Comment(text: text, at: ago(minutes)) }
        func agent(_ name: String, _ text: String, _ minutes: Double) -> Pin.Comment {
            Pin.Comment(text: text, agent: true, agentName: name, at: ago(minutes))
        }
        func point(_ x: CGFloat, _ y: CGFloat) -> Pin.Place { .point(CGPoint(x: x, y: y)) }

        bandPins = []
        for band in [Self.lightBand, Self.darkBand] {
            let y = band.minY + 78
            let area = CGRect(x: band.minX + 96, y: band.minY + 34, width: 100, height: 44)
            bandPins += [
                Pin(id: UUID(), number: 1, place: point(40, y), comments: [person("The search field loses its focus ring here.", 6)]),
                Pin(id: UUID(), number: 2, place: .area(area, tip: .bottomRight), comments: [person("These three rows should line up.", 5)]),
                Pin(id: UUID(), number: 3, place: point(262, y), comments: [person("Too much space above the title.", 5)]),
                Pin(id: UUID(), number: 4, place: point(268, y - 3), comments: [person("And below it.", 4)]),
                Pin(id: UUID(), number: 5, place: point(352, y), comments: [agent("Claude", "This label is cut off at narrow widths.", 4)]),
                Pin(id: UUID(), number: 6, place: point(424, y), comments: [agent("Codex", "The empty state has no way back to the list.", 3)]),
                Pin(id: UUID(), number: 7, place: point(496, y),
                    comments: [person("Why does this spinner never stop?", 3), agent("Claude", "It waited for a reply that never came. It stops now.", 2)]),
                Pin(id: UUID(), number: 8, place: point(568, y),
                    comments: [person("The badge overlaps the icon.", 3), agent("Codex", "Moved it to the corner.", 2)]),
                Pin(id: UUID(), number: 9, place: point(640, y), comments: [person("Typo in the heading.", 9), agent("Claude", "Fixed.", 8)],
                    resolved: Pin.Resolution(agent: true, agentName: "Claude", at: ago(8))),
                Pin(id: UUID(), number: 10, place: point(712, y),
                    comments: [person("The tooltip covers the button it describes.", 2), agent("Claude", "It opens above the button now.", 1),
                               person("Thanks, that reads better.", 1)]),
            ]
        }

        let band = Self.popoverBand
        func at(_ column: Int, _ row: Int) -> Pin.Place {
            point(band.minX + 40 + CGFloat(column) * 370, band.minY + (row == 0 ? 160 : 385))
        }
        let reply = person("Good catch, thanks.", 0.5)
        let tagged = person("@Claude can it keep its label beside the icon?", 1)
        samples = [
            Sample(title: "A thread, the pointer on its first comment, Claude at work on its last",
                   pin: Pin(id: UUID(), number: 11, place: at(0, 0), comments: [
                       person("The Save button drops below the fold on a 13-inch screen.", 4),
                       agent("Claude", "Moved it into the toolbar, so it stays in view at every window height.", 3),
                       tagged,
                   ]), composer: Self.composer(nil),
                   live: PinLiveComments(shown: [tagged.id: CommentDeliveries.Shown(state: .sent, client: .claude, reason: nil, session: Self.session)],
                                         workingOn: [tagged.id: .claude]), holdsButtons: true),
            Sample(title: "Typing, with the agent at work",
                   pin: Pin(id: UUID(), number: 12, place: at(1, 0), comments: [person("This spacing feels tight next to the avatar.", 1)]),
                   composer: Self.composer(nil, draft: "Try 8 points and see how it reads"),
                   live: PinLiveComments(shown: [:], working: .claude)),
            Sample(title: "Resolved by Claude",
                   pin: Pin(id: UUID(), number: 13, place: at(2, 0), comments: [
                       person("The error message wraps onto three lines.", 6),
                       agent("Claude", "Shortened it to one line, with the details in its tooltip.", 5),
                   ], resolved: Pin.Resolution(agent: true, agentName: "Claude", at: ago(5))),
                   composer: Self.composer(nil)),
            Sample(title: "A new pin", pin: Pin(id: UUID(), number: 0, place: at(0, 1), comments: []), composer: Self.composer(nil)),
            Sample(title: "Codex's pin, a reply that did not go and one queued", pin: Self.codexPin(at: at(1, 1), ago: ago),
                   composer: Self.composer(nil)),
            Sample(title: "A reply coming and going",
                   pin: Pin(id: UUID(), number: 15, place: at(2, 1), comments: [agent("Claude", "The chart's legend overlaps its last bar.", 2), reply]),
                   composer: Self.composer(nil), comesAndGoes: reply),
        ]
        if let codex = samples.firstIndex(where: { $0.pin.number == 14 }) {
            let replies = samples[codex].pin.comments.dropFirst()
            if let failed = replies.first {
                samples[codex].live.shown[failed.id] = CommentDeliveries.Shown(state: .failed, client: .codex, reason: SubmissionOutcome.internalReason)
            }
            if let queued = replies.dropFirst().first {
                samples[codex].live.shown[queued.id] = CommentDeliveries.Shown(state: .queued, client: .codex, reason: QueuedLine.Hold.notOpen.reason)
            }
        }
    }

    private static let session = TagSession(address: AgentAddress(client: .claude, id: "lab"))

    private static func codexPin(at place: Pin.Place, ago: (Double) -> Date) -> Pin {
        Pin(id: UUID(), number: 14, place: place, comments: [
            Pin.Comment(text: "The empty state has no way back to the list.", agent: true, agentName: "Codex", at: ago(3)),
            Pin.Comment(text: "Add a Back button there.", at: ago(2)),
            Pin.Comment(text: "And keep the list's scroll position.", at: ago(1)),
        ])
    }

    /// The composer of a popover the lab opened, which leaves the keys with the lab until the person
    /// clicks into it.
    private static func composer(_ editing: Int?, draft: String = "") -> EditorCore.Composer {
        EditorCore.Composer(pin: UUID(), editing: editing, draft: draft, takesKeys: false)
    }

    // MARK: The picture and the labels

    /// The bands: a light screenshot and a dark one, with a few blocks standing in for their content,
    /// and the popovers' band in the window's appearance. The pins read the picture's brightness, as
    /// the editor's read the screenshot's.
    func paintPicture() {
        let scale = window?.backingScaleFactor ?? 2
        let width = Int(Self.size.width * scale), height = Int(Self.size.height * scale)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) else { return }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        func fill(_ rect: CGRect, _ white: CGFloat) {
            context.setFillColor(gray: white, alpha: 1)
            context.fill(rect)
        }
        fill(Self.lightBand, 0.96)
        fill(Self.darkBand, 0.12)
        fill(Self.popoverBand, dark ? 0.17 : 0.9)
        for (band, block) in [(Self.lightBand, CGFloat(0.86)), (Self.darkBand, 0.22)] {
            for x in stride(from: band.minX + 24, to: band.maxX - 200, by: 150) {
                fill(CGRect(x: x, y: band.minY + 18, width: 110, height: 8), block)
            }
            // The card the flat pins sit on.
            fill(CGRect(x: band.minX + 930, y: band.minY + 22, width: 160, height: 86), band == Self.lightBand ? 0.8 : 0.3)
        }
        guard let image = context.makeImage() else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.contents = image
        picture.contentsScale = scale
        CATransaction.commit()
        pins.backdrop = LivePacket.Luminance(image, frame: bounds)
        pins.behind.show(image, pixels: bounds.size)
        labels.forEach { $0.textColor = labelColor(at: $0.frame.origin) }
    }

    private static let labelWidth: CGFloat = 120, labelGap: CGFloat = 6

    func makeLabels() {
        var words: [(text: String, origin: CGPoint, width: CGFloat)] = []
        for band in [Self.lightBand, Self.darkBand] {
            let y = band.minY + 100
            let row: [(text: String, x: CGFloat)] = [("Point", 22), ("Area, selected", 96), ("Cluster", 250), ("Claude", 340), ("Codex", 412),
                                                     ("Claude answered", 470), ("Codex answered", 550), ("Resolved", 622), ("Hover card", 694)]
            // A caption wraps before the next one in its row starts.
            for (index, caption) in row.enumerated() {
                let room = row.indices.contains(index + 1) ? row[index + 1].x - caption.x - Self.labelGap : Self.labelWidth
                words.append((caption.text, CGPoint(x: caption.x, y: y), min(room, Self.labelWidth)))
            }
            words.append(("On a card", CGPoint(x: 938, y: band.minY + 4), Self.labelWidth))
        }
        let band = Self.popoverBand
        for (index, sample) in samples.enumerated() {
            let column = CGFloat(index % 3), row = index / 3
            words.append((sample.title, CGPoint(x: band.minX + 16 + column * 370, y: band.minY + (row == 0 ? 186 : 411)), Self.labelWidth))
        }
        for (text, origin, width) in words {
            let label = NSTextField(wrappingLabelWithString: text)
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            label.preferredMaxLayoutWidth = width
            label.frame = CGRect(origin: origin, size: label.fittingSize)
            label.textColor = labelColor(at: origin)
            addSubview(label)
            labels.append(label)
        }
    }

    private func labelColor(at point: CGPoint) -> NSColor {
        if Self.lightBand.contains(point) { return NSColor(white: 0, alpha: 0.55) }
        if Self.darkBand.contains(point) { return NSColor(white: 1, alpha: 0.6) }
        return NSColor(white: dark ? 1 : 0, alpha: dark ? 0.6 : 0.55)
    }
}
