import Foundation

public enum MouseButton: String, Codable, Equatable, Sendable { case left, right, middle }

public enum GesturePhase: Equatable, Sendable { case began, changed, ended }

/// What the touch surface asked for. The app layer turns these into CGEvents.
public enum GestureAction: Equatable, Sendable {
    /// Relative cursor motion in screen points.
    case moveCursor(dx: Double, dy: Double)
    case click(MouseButton)
    /// Pixel scroll amounts, already direction-adjusted for natural scrolling.
    case scroll(dx: Double, dy: Double, phase: GesturePhase)
    /// Magnification change (+ = zoom in), like a trackpad pinch.
    case zoom(Double, phase: GesturePhase)
}

public struct GestureSettings: Equatable, Sendable {
    public var tapToClick = true
    public var pinchToZoom = true
    public var naturalScrolling = true
    /// Screen points per touch unit for one-finger pointing.
    public var pointerSpeed = 0.6
    /// Pixels per touch unit for two-finger scrolling.
    public var scrollSpeed = 0.35
    /// Touch units of finger spread per 1.0 of magnification.
    public var pinchUnitsPerMagnification = 1200.0
    /// A tap must lift within this many seconds...
    public var tapMaxDuration = 0.25
    /// ...after moving no more than this many touch units (~2 mm).
    public var tapMaxMovement = 60.0
    /// Spread change (touch units) needed before two fingers count as a pinch.
    public var pinchStartThreshold = 80.0
    /// Centroid motion (touch units) needed before two fingers count as a scroll.
    public var scrollStartThreshold = 20.0
    /// Ignore touch for this long after the pen leaves range (palm rejection).
    public var penGraceSeconds = 0.3

    public init() {}
}

/// Trackpad-style gestures for the touch surface, with palm rejection.
///
/// 1 finger: move the pointer; quick tap = left click.
/// 2 fingers: scroll, or pinch to zoom; quick tap = right click.
/// 3+ fingers: ignored.
/// While the pen is in range (and briefly after), all touch is ignored, and a
/// hand that was resting on the tablet must lift completely before touch resumes.
public struct GestureEngine: Sendable {
    public var settings: GestureSettings

    private enum TwoFingerMode { case undecided, scroll, zoom }

    private var previous: [Int: TouchContact] = [:]
    private var sessionActive = false
    private var sessionStart: TimeInterval = 0
    private var maxFingers = 0
    private var travel = 0.0
    private var twoMode: TwoFingerMode = .undecided
    private var twoStartCentroid = (x: 0.0, y: 0.0)
    private var twoStartSpread = 0.0
    private var lastCentroid = (x: 0.0, y: 0.0)
    private var lastSpread = 0.0
    private var suppressed = false
    private var penLeftAt: TimeInterval = -.infinity

    public init(settings: GestureSettings = GestureSettings()) {
        self.settings = settings
    }

    /// Call on every pen report so palm rejection knows exactly when the pen left.
    public mutating func penUpdate(inRange: Bool, time: TimeInterval) -> [GestureAction] {
        guard inRange else { return [] }
        let out = endTwoFingerMode()
        resetSession()
        suppressed = true
        penLeftAt = time
        return out
    }

    public mutating func update(contacts: [TouchContact], penInRange: Bool, time: TimeInterval) -> [GestureAction] {
        var out: [GestureAction] = []

        // Palm rejection.
        if penInRange {
            out += endTwoFingerMode()
            resetSession()
            suppressed = true
            penLeftAt = time
            return out
        }
        if suppressed {
            if contacts.isEmpty && time - penLeftAt >= settings.penGraceSeconds {
                suppressed = false
            }
            return out
        }

        if contacts.isEmpty {
            if sessionActive {
                out += endTwoFingerMode()
                if settings.tapToClick,
                   time - sessionStart <= settings.tapMaxDuration,
                   travel <= settings.tapMaxMovement {
                    if maxFingers == 1 { out.append(.click(.left)) }
                    else if maxFingers == 2 { out.append(.click(.right)) }
                }
            }
            resetSession()
            return out
        }

        if !sessionActive {
            sessionActive = true
            sessionStart = time
            maxFingers = contacts.count
            travel = 0
            previous = byID(contacts)
            if contacts.count == 2 { startTwoFinger(contacts) }
            return out
        }

        let countChanged = contacts.count != previous.count
        maxFingers = max(maxFingers, contacts.count)

        // Movement of fingers that were already down (for tap detection).
        for c in contacts {
            if let p = previous[c.id] {
                travel += hypot(Double(c.x - p.x), Double(c.y - p.y))
            }
        }

        if countChanged {
            // Finger added or lifted: re-baseline to avoid jumps.
            out += endTwoFingerMode()
            if contacts.count == 2 { startTwoFinger(contacts) }
            previous = byID(contacts)
            return out
        }

        switch contacts.count {
        case 1 where maxFingers == 1:
            let c = contacts[0]
            if let p = previous[c.id] {
                let dx = Double(c.x - p.x) * settings.pointerSpeed
                let dy = Double(c.y - p.y) * settings.pointerSpeed
                if dx != 0 || dy != 0 { out.append(.moveCursor(dx: dx, dy: dy)) }
            }
        case 2:
            out += twoFinger(contacts)
        default:
            break
        }
        previous = byID(contacts)
        return out
    }

    // MARK: - Two fingers

    private mutating func startTwoFinger(_ contacts: [TouchContact]) {
        twoMode = .undecided
        let c = centroid(contacts), s = spread(contacts)
        twoStartCentroid = c; lastCentroid = c
        twoStartSpread = s; lastSpread = s
    }

    private mutating func twoFinger(_ contacts: [TouchContact]) -> [GestureAction] {
        let c = centroid(contacts), s = spread(contacts)
        var out: [GestureAction] = []
        if twoMode == .undecided {
            let moved = hypot(c.x - twoStartCentroid.x, c.y - twoStartCentroid.y)
            let spreadChange = abs(s - twoStartSpread)
            if settings.pinchToZoom && spreadChange >= settings.pinchStartThreshold && spreadChange > moved {
                twoMode = .zoom
                out.append(.zoom((s - twoStartSpread) / settings.pinchUnitsPerMagnification, phase: .began))
            } else if moved >= settings.scrollStartThreshold {
                twoMode = .scroll
                out.append(scrollAction(dx: c.x - twoStartCentroid.x, dy: c.y - twoStartCentroid.y, phase: .began))
            }
        } else if twoMode == .scroll {
            let dx = c.x - lastCentroid.x, dy = c.y - lastCentroid.y
            if dx != 0 || dy != 0 { out.append(scrollAction(dx: dx, dy: dy, phase: .changed)) }
        } else if twoMode == .zoom {
            let d = s - lastSpread
            if d != 0 { out.append(.zoom(d / settings.pinchUnitsPerMagnification, phase: .changed)) }
        }
        lastCentroid = c
        lastSpread = s
        return out
    }

    private func scrollAction(dx: Double, dy: Double, phase: GesturePhase) -> GestureAction {
        // Natural scrolling: content follows the fingers (fingers down → content down).
        let sign = settings.naturalScrolling ? 1.0 : -1.0
        return .scroll(dx: dx * settings.scrollSpeed * sign, dy: dy * settings.scrollSpeed * sign, phase: phase)
    }

    private mutating func endTwoFingerMode() -> [GestureAction] {
        defer { twoMode = .undecided }
        switch twoMode {
        case .scroll: return [.scroll(dx: 0, dy: 0, phase: .ended)]
        case .zoom: return [.zoom(0, phase: .ended)]
        case .undecided: return []
        }
    }

    private mutating func resetSession() {
        sessionActive = false
        previous = [:]
        maxFingers = 0
        travel = 0
        twoMode = .undecided
    }

    private func byID(_ contacts: [TouchContact]) -> [Int: TouchContact] {
        Dictionary(uniqueKeysWithValues: contacts.map { ($0.id, $0) })
    }

    private func centroid(_ cs: [TouchContact]) -> (x: Double, y: Double) {
        let n = Double(cs.count)
        return (cs.reduce(0) { $0 + Double($1.x) } / n, cs.reduce(0) { $0 + Double($1.y) } / n)
    }

    private func spread(_ cs: [TouchContact]) -> Double {
        guard cs.count >= 2 else { return 0 }
        return hypot(Double(cs[0].x - cs[1].x), Double(cs[0].y - cs[1].y))
    }
}
