import CoreGraphics
import Foundation

extension LivePacket {
    /// Whether every window `plan` names was there to be captured.
    func shows(_ plan: Plan) -> Bool {
        switch plan {
        case .window(let id): id == nil || windowID == id
        case .area(_, let inArea, let onTheirOwn): windows.count == inArea.count && alone.count == onTheirOwn.count
        }
    }

    /// The same pictures of the screen with `ink` where it is now, for ones that cannot be taken again.
    func redrawn(with ink: [Mark], style: TextStyle, markStyle: MarkStyle) async throws -> LivePacket {
        let drawn = ink.filter { !onPanels.contains($0.id) }
        return try await Task.detached(priority: .userInitiated) { [self] in
            let pixels = CGSize(width: capture.width, height: capture.height), readerScale = Stitch.readerScale(pixels)
            guard let inked = Self.draw(drawn, on: capture, frame: frame, style: style, markStyle: markStyle),
                  let png = Self.png(inked, scale: readerScale) else {
                throw Failure(reason: "Vignette couldn't draw the ink into the picture.", detail: "moved")
            }
            var moved = self
            moved.picture = png
            moved.detail = Self.detail(of: inked, around: drawn, in: frame, readerScale: readerScale)
            for index in alone.indices { try moved.alone[index].redraw(with: ink, style: style, markStyle: markStyle) }
            return moved
        }.value
    }

    /// The part round the ink at full detail, when the resize leaves fewer pixels than points: small text no longer reads then.
    static func detail(of inked: CGImage, around ink: [Mark], in frame: CGRect, readerScale: CGFloat) -> (png: Data, box: CGRect)? {
        let pixels = CGSize(width: inked.width, height: inked.height)
        guard readerScale * pixels.width / frame.width < 1, let box = detailBox(around: ink, in: frame),
              let crop = inked.cropping(to: CGRect(x: box.minX * pixels.width, y: box.minY * pixels.height,
                                                   width: box.width * pixels.width, height: box.height * pixels.height).integral),
              let png = png(crop, scale: Stitch.readerScale(CGSize(width: crop.width, height: crop.height))) else { return nil }
        return (png, box)
    }
}

extension LivePacket.Alone {
    fileprivate mutating func redraw(with ink: [Mark], style: TextStyle, markStyle: MarkStyle) throws {
        picture = try Self.picture(of: ink.filter { drawn.contains($0.id) }, on: capture, frame: frame, style: style, markStyle: markStyle)
    }

    static func picture(of ink: [Mark], on capture: CGImage, frame: CGRect, style: TextStyle, markStyle: MarkStyle) throws -> Data {
        guard let inked = LivePacket.draw(ink, on: capture, frame: frame, style: style, markStyle: markStyle),
              let png = LivePacket.png(inked, scale: Stitch.readerScale(CGSize(width: inked.width, height: inked.height))) else {
            throw LivePacket.Failure(reason: "Vignette couldn't draw the ink into the picture.", detail: "alone")
        }
        return png
    }
}
