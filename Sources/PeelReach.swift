import CoreGraphics
import Foundation
import simd

extension PeelSheets {
    private static let samples = 12
    private static let reachSeconds = 0.8
    private static let reachMargin: CGFloat = 24

    /// Everything the sheets and their shadows will pass over in the time to come, or null with no sheet.
    func reach(from: TimeInterval, drop: Double, mesh: (ScreenshotKey) -> PeelMesh?) -> CGRect {
        var area = CGRect.null
        for sheet in sheets {
            guard let mesh = mesh(sheet.key) else { continue }
            for sample in 0...Self.samples {
                let shape: SheetShape, place: SIMD2<Double>
                if sheet.phase == .covering {
                    shape = sheet.run.path.shape(at: sheet.run.path.total * Double(sample) / Double(Self.samples))
                    place = sheet.place.target
                } else {
                    let time = from + Self.reachSeconds * Double(sample) / Double(Self.samples)
                    shape = sheet.run.shape(at: time)
                    place = sheet.place.at(time)
                }
                area = area.union(PeelDrawing.shadowFrame(of: shape, mesh: mesh, place: place, scale: max(1, sheet.width.target.x), drop: drop))
            }
            let place = sheet.place.at(from)
            area = area.union(CGRect(x: place.x - mesh.size.width / 2, y: place.y - mesh.size.height / 2, width: mesh.size.width, height: mesh.size.height))
        }
        return area.isNull ? area : area.insetBy(dx: -Self.reachMargin, dy: -Self.reachMargin)
    }
}
