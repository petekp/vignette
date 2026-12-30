import Metal

/// The values a drawing of a gel hands the shader. A few go with the drawing's own commands, since a pin that moves has new ones
/// at each step and a buffer costs more to make than they do to copy.
struct GelValues<Value: BitwiseCopyable> {
    private enum Kept { case few([Value]), many(MTLBuffer) }
    private let kept: Kept

    /// The most bytes Metal takes with a command.
    private static var mostWithCommands: Int { 4096 }

    /// Nil for no values, or when there is no memory for them.
    init?(_ values: [Value], device: MTLDevice) {
        guard !values.isEmpty else { return nil }
        let length = Self.length(of: values)
        if length <= Self.mostWithCommands {
            kept = .few(values)
        } else {
            guard let buffer = device.makeBuffer(bytes: values, length: length) else { return nil }
            kept = .many(buffer)
        }
    }

    private static func length(of values: [Value]) -> Int { values.count * MemoryLayout<Value>.stride }

    func setVertex(on encoder: MTLRenderCommandEncoder, at index: Int) {
        switch kept {
        case .few(let values): encoder.setVertexBytes(values, length: Self.length(of: values), index: index)
        case .many(let buffer): encoder.setVertexBuffer(buffer, offset: 0, index: index)
        }
    }

    func setFragment(on encoder: MTLRenderCommandEncoder, at index: Int) {
        switch kept {
        case .few(let values): encoder.setFragmentBytes(values, length: Self.length(of: values), index: index)
        case .many(let buffer): encoder.setFragmentBuffer(buffer, offset: 0, index: index)
        }
    }
}
