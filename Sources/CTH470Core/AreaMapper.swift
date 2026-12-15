import CoreGraphics
import Foundation

/// Maps absolute pen coordinates onto a screen rectangle (global display
/// coordinates, origin at the top-left of the main display, as CGEvent uses).
public struct AreaMapper: Equatable, Sendable {
    public let model: TabletModel
    public let screen: CGRect
    /// The part of the tablet that's used, in tablet units.
    public let activeArea: CGRect
    public let leftHanded: Bool

    /// - keepAspectRatio: shrink the tablet area so a circle drawn on the tablet
    ///   is a circle on screen (Wacom's "force proportions"). The area is anchored
    ///   at the top-left of the tablet (top-right... after the 180° turn when left-handed).
    public init(model: TabletModel, screen: CGRect, keepAspectRatio: Bool, leftHanded: Bool) {
        self.model = model
        self.screen = screen
        self.leftHanded = leftHanded
        let tw = Double(model.penMaxX), th = Double(model.penMaxY)
        var w = tw, h = th
        if keepAspectRatio, screen.width > 0, screen.height > 0 {
            let screenAspect = screen.width / screen.height
            if tw / th > screenAspect {
                w = th * screenAspect   // tablet is wider than the screen: trim width
            } else {
                h = tw / screenAspect   // tablet is taller than the screen: trim height
            }
        }
        self.activeArea = CGRect(x: 0, y: 0, width: w, height: h)
    }

    public func map(x: Int, y: Int) -> CGPoint {
        var tx = Double(x), ty = Double(y)
        if leftHanded {
            tx = Double(model.penMaxX) - tx
            ty = Double(model.penMaxY) - ty
        }
        let nx = min(max((tx - activeArea.minX) / activeArea.width, 0), 1)
        let ny = min(max((ty - activeArea.minY) / activeArea.height, 0), 1)
        // Keep the point inside the last pixel so it stays on this display.
        let px = screen.minX + nx * max(screen.width - 1, 0)
        let py = screen.minY + ny * max(screen.height - 1, 0)
        return CGPoint(x: px, y: py)
    }
}

/// Pressure 0...maxPressure → 0...1 with an adjustable curve
/// (curve < 1 = softer feel, > 1 = firmer).
public func normalizedPressure(_ raw: Int, model: TabletModel, curve: Double) -> Double {
    guard model.maxPressure > 0 else { return 0 }
    let p = min(max(Double(raw) / Double(model.maxPressure), 0), 1)
    let c = curve > 0 ? curve : 1
    return pow(p, c)
}
