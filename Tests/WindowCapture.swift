import AppKit
import XCTest

extension NSWindow {
    @MainActor
    func capture(nominal: Bool = true, until ready: (NSBitmapImageRep) -> Bool) throws -> NSBitmapImageRep {
        typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        let symbol = try XCTUnwrap(dlsym(dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW), "CGWindowListCreateImage"),
                                   "CGWindowListCreateImage is gone; this test needs another way to see the window")
        let createImage = unsafeBitCast(symbol, to: CreateImage.self)
        setFrameOrigin(NSPoint(x: -30000, y: -30000))
        animationBehavior = .none
        orderFrontRegardless()
        defer { orderOut(nil) }
        let deadline = Date(timeIntervalSinceNow: 5)
        while true {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            let options = CGWindowImageOption.boundsIgnoreFraming.rawValue | (nominal ? CGWindowImageOption.nominalResolution.rawValue : 0)
            if let image = createImage(.null, CGWindowListOption.optionIncludingWindow.rawValue, CGWindowID(windowNumber), options)?.takeRetainedValue() {
                let rep = NSBitmapImageRep(cgImage: image)
                if ready(rep) { return rep }
                if Date() > deadline {
                    try Self.skipIfEveryDisplayIsAsleep()
                    return rep
                }
            } else if Date() > deadline {
                try Self.skipIfEveryDisplayIsAsleep()
                return try XCTUnwrap(nil, "the window server gave no picture of the window")
            }
        }
    }

    private static func skipIfEveryDisplayIsAsleep() throws {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return }
        let everyDisplayIsAsleep = displays.prefix(Int(count)).allSatisfy { CGDisplayIsAsleep($0) != 0 }
        if everyDisplayIsAsleep {
            throw XCTSkip("Every display is asleep, so the window server drew no new picture of the test window. Wake a display and run again.")
        }
    }
}
