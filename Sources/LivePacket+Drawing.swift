import AppKit

extension LivePacket {
    /// The number of each of the person's marks on the window, and of `also`: a pin's own, and a stroke's
    /// from 1 in the order they were drawn.
    static func numbered(_ ink: [Mark], in frame: CGRect, also: Set<Mark.ID> = []) -> [Mark.ID: Int] {
        let strokes = ink.filter { also.contains($0.id) || $0.askedExtent()?.intersects(frame) ?? false }
        return Dictionary(uniqueKeysWithValues: strokes.enumerated().map { ($1.id, $1.livePin?.number ?? $0 + 1) })
    }

    /// The capture with `ink` drawn over it, and each stroke's number beside it, at the capture's own size.
    static func draw(_ ink: [Mark], numbers: [Mark.ID: Int], on capture: CGImage, frame: CGRect, style: TextStyle,
                             markStyle: MarkStyle) -> CGImage? {
        let space = capture.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: capture.width, height: capture.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(capture, in: CGRect(x: 0, y: 0, width: capture.width, height: capture.height))
        // From here on the units are the marks' own: global top-left points.
        let scale = CGFloat(capture.width) / frame.width
        context.translateBy(x: 0, y: CGFloat(capture.height))
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -frame.minX, y: -frame.minY)
        let strokes = ink.filter { $0.livePin == nil }
        for mark in strokes { mark.draw(in: context, pointScale: 1, imageWidth: frame.maxX, style: style, markStyle: markStyle) }
        // Ink numbered for another picture has its badge there.
        for mark in strokes where mark.shapeExtent?.intersects(frame) == true {
            if let number = numbers[mark.id] { drawNumber(number, beside: mark, in: context, frame: frame, markStyle: markStyle) }
        }
        drawPins(ink, in: context, frame: frame, scale: scale, style: style, markStyle: markStyle)
        return context.makeImage()
    }

    /// `marks`, in global top-left points, as a drawing of `capture` holds them: in its pixels, with
    /// sizes in points of `scale`. Each is a new mark with the same geometry and author, so what
    /// only live ink keeps on a mark, such as its notice or its popover, stays behind.
    func drawingMarks(_ marks: [Mark]) -> [Mark] {
        let scale = scale
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - frame.minX) * scale, y: (p.y - frame.minY) * scale) }
        func rect(_ r: CGRect) -> CGRect { CGRect(origin: point(r.origin), size: CGSize(width: r.width * scale, height: r.height * scale)) }
        return marks.map { mark in
            let geometry: Mark.Geometry
            switch mark.geometry {
            case .rectangle(let box): geometry = .rectangle(rect(box))
            case .ellipse(let box): geometry = .ellipse(rect(box))
            case .arrow(var arrow):
                arrow.start = point(arrow.start)
                arrow.end = point(arrow.end)
                arrow.bend *= scale
                arrow.via = arrow.via.map(point)
                geometry = .arrow(arrow)
            case .text(var text):
                text.origin = point(text.origin)
                text.wrap = text.wrap.map { $0 * scale }
                geometry = .text(text)
            }
            return Mark(geometry: geometry, agent: mark.agent, agentName: mark.agentName)
        }
    }

    /// A badge's radius, in points.
    private static let badgeRadius: CGFloat = 9

    /// A round badge in the person's colour with `number` in white, outside the stroke where a hand
    /// would write it: past an arrow's tail, or off a loop's top-left. `context` is in global top-left
    /// points.
    private static func drawNumber(_ number: Int, beside mark: Mark, in context: CGContext, frame: CGRect, markStyle: MarkStyle) {
        let r = badgeRadius
        var center: CGPoint
        switch mark.geometry {
        case .arrow(let arrow):
            let dx = arrow.start.x - arrow.end.x, dy = arrow.start.y - arrow.end.y
            let length = max(1, hypot(dx, dy))
            center = CGPoint(x: arrow.start.x + dx / length * (r + 4), y: arrow.start.y + dy / length * (r + 4))
        case .ellipse(let box):
            let edge = CGPoint(x: box.midX - box.width / 2 * 0.7071, y: box.midY - box.height / 2 * 0.7071)
            center = CGPoint(x: edge.x - (r + 3) * 0.7071, y: edge.y - (r + 3) * 0.7071)
        case .rectangle(let box):
            center = CGPoint(x: box.minX - r - 2, y: box.minY - r - 2)
        case .text:
            return
        }
        center.x = min(max(center.x, frame.minX + r + 1), frame.maxX - r - 1)
        center.y = min(max(center.y, frame.minY + r + 1), frame.maxY - r - 1)
        let badge = CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)
        context.setFillColor(markStyle.color(.person))
        context.fillEllipse(in: badge)
        context.setStrokeColor(markStyle.edgeColor.cgColor)
        context.setLineWidth(1.5)
        context.strokeEllipse(in: badge)
        let font = NSFont.systemFont(ofSize: number < 10 ? 11 : 9, weight: .bold)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "\(number)", attributes: [.font: font, .foregroundColor: NSColor.white]))
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.saveGState()
        // The context runs y down; text is drawn y up, so it is flipped about its own baseline.
        context.textMatrix = .identity
        context.translateBy(x: center.x - bounds.midX, y: center.y + bounds.midY)
        context.scaleBy(x: 1, y: -1)
        CTLineDraw(line, context)
        context.restoreGState()
    }

    /// `image` as a PNG whose DPI says `pointScale` pixels per point, as a macOS screenshot's does,
    /// so its card and its copies show it at the window's size.
    static func screenshotPNG(_ image: CGImage, pointScale: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        let dpi = 72 * pointScale
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    static func png(_ image: CGImage, scale: CGFloat) -> Data? {
        var image = image
        if scale < 1 {
            let width = max(1, Int((CGFloat(image.width) * scale).rounded())), height = max(1, Int((CGFloat(image.height) * scale).rounded()))
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let scaled = context.makeImage() else { return nil }
            image = scaled
        }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// The part of the window round the new ink sent at full detail: as large as a reader takes
    /// without resizing at 2x, centred on the ink and kept inside the window, in fractions of it.
    static func detailBox(around ink: [Mark], in frame: CGRect) -> CGRect? {
        let extent = ink.compactMap { $0.askedExtent() }.reduce(CGRect.null) { $0.union($1) }
        guard !extent.isNull else { return nil }
        let size = CGSize(width: min(frame.width, 784), height: min(frame.height, 560))
        var origin = CGPoint(x: extent.midX - size.width / 2, y: extent.midY - size.height / 2)
        origin.x = min(max(origin.x, frame.minX), frame.maxX - size.width)
        origin.y = min(max(origin.y, frame.minY), frame.maxY - size.height)
        return CGRect(x: (origin.x - frame.minX) / frame.width, y: (origin.y - frame.minY) / frame.height,
                      width: size.width / frame.width, height: size.height / frame.height)
    }
}
