import AppKit
import CTH470Core
import CoreGraphics

/// Posts pen, touch and button output as CGEvents. Pen events carry tablet
/// data (subtype, pressure, proximity) so drawing apps see a real tablet.
final class EventPoster {
    private let source = CGEventSource(stateID: .hidSystemState)
    private var tool: PenTool = .pen
    private var model: TabletModel = .cth470
    private var lastRawX = 0, lastRawY = 0

    // Click counting so double/triple clicks work from the pen and taps.
    private var lastDownTime: TimeInterval = 0
    private var lastDownPoint = CGPoint.zero
    private var lastDownButton: MouseButton?
    private var clickCount = 1

    // Pinch → zoom keystrokes.
    private var zoomAccumulator = 0.0

    private let deviceID: Int64 = 0x470
    private let pointerSerial: Int64 = 1

    func setModel(_ m: TabletModel) { model = m }
    func noteRaw(x: Int, y: Int) { lastRawX = x; lastRawY = y }

    // MARK: - Pen

    func post(_ o: PenOutput) {
        switch o {
        case let .proximity(entering, t):
            tool = t
            postProximity(entering: entering)
        case let .move(p, pressure, held):
            let type: CGEventType
            switch held {
            case .left?: type = .leftMouseDragged
            case .right?: type = .rightMouseDragged
            case .middle?: type = .otherMouseDragged
            case nil: type = .mouseMoved
            }
            postMouse(type, at: p, button: held ?? .left, pressure: pressure, tablet: true)
        case let .button(b, down, p, pressure):
            postMouse(mouseType(b, down: down), at: p, button: b, pressure: pressure, tablet: true)
        case let .doubleClick(p):
            for n in 1...2 {
                postMouse(.leftMouseDown, at: p, button: .left, pressure: 1, tablet: true, forcedClickCount: n)
                postMouse(.leftMouseUp, at: p, button: .left, pressure: 0, tablet: true, forcedClickCount: n)
            }
        case let .keystroke(key, mods):
            postKeystroke(key, modifiers: mods)
        }
    }

    // MARK: - Touch

    func post(_ g: GestureAction) {
        switch g {
        case let .moveCursor(dx, dy):
            let p = clampToDisplays(CGPoint(x: currentLocation.x + dx, y: currentLocation.y + dy))
            postMouse(.mouseMoved, at: p, button: .left, pressure: 0, tablet: false)
        case let .click(b):
            let p = currentLocation
            postMouse(mouseType(b, down: true), at: p, button: b, pressure: 0, tablet: false)
            postMouse(mouseType(b, down: false), at: p, button: b, pressure: 0, tablet: false)
        case let .scroll(dx, dy, phase):
            guard let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                                  wheel1: Int32(dy.rounded()), wheel2: Int32(dx.rounded()), wheel3: 0) else { return }
            e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            e.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: dy)
            e.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: dx)
            e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: dy / 10)
            e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: dx / 10)
            e.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase == .began ? 1 : phase == .changed ? 2 : 4)
            e.post(tap: .cghidEventTap)
        case let .zoom(delta, phase):
            // macOS has no public way to synthesize a pinch, so pinch sends the
            // standard zoom shortcuts (⌘= / ⌘-) every 0.15 of magnification.
            if phase == .began { zoomAccumulator = 0 }
            zoomAccumulator += delta
            while zoomAccumulator >= 0.15 { postKeystroke("=", modifiers: ["cmd"]); zoomAccumulator -= 0.15 }
            while zoomAccumulator <= -0.15 { postKeystroke("-", modifiers: ["cmd"]); zoomAccumulator += 0.15 }
            if phase == .ended { zoomAccumulator = 0 }
        }
    }

    // MARK: - Pad buttons

    func pad(_ action: ButtonAction, down: Bool) {
        let p = currentLocation
        if let b = action.mouseButton {
            postMouse(mouseType(b, down: down), at: p, button: b, pressure: 0, tablet: false)
            return
        }
        guard down else { return }
        switch action.type {
        case .doubleClick:
            for n in 1...2 {
                postMouse(.leftMouseDown, at: p, button: .left, pressure: 0, tablet: false, forcedClickCount: n)
                postMouse(.leftMouseUp, at: p, button: .left, pressure: 0, tablet: false, forcedClickCount: n)
            }
        case .keystroke:
            if let key = action.key { postKeystroke(key, modifiers: action.modifiers ?? []) }
        default: break
        }
    }

    // MARK: - Low level

    private var currentLocation: CGPoint { CGEvent(source: nil)?.location ?? .zero }

    private func mouseType(_ b: MouseButton, down: Bool) -> CGEventType {
        switch b {
        case .left: return down ? .leftMouseDown : .leftMouseUp
        case .right: return down ? .rightMouseDown : .rightMouseUp
        case .middle: return down ? .otherMouseDown : .otherMouseUp
        }
    }

    private func cgButton(_ b: MouseButton) -> CGMouseButton {
        switch b { case .left: return .left; case .right: return .right; case .middle: return .center }
    }

    private func postMouse(_ type: CGEventType, at p: CGPoint, button: MouseButton, pressure: Double,
                           tablet: Bool, forcedClickCount: Int? = nil) {
        guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p,
                              mouseButton: cgButton(button)) else { return }
        let isDown = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(type)
        let isUp = [.leftMouseUp, .rightMouseUp, .otherMouseUp].contains(type)
        if let n = forcedClickCount {
            e.setIntegerValueField(.mouseEventClickState, value: Int64(n))
        } else if isDown {
            let now = ProcessInfo.processInfo.systemUptime
            if lastDownButton == button, now - lastDownTime <= NSEvent.doubleClickInterval,
               hypot(p.x - lastDownPoint.x, p.y - lastDownPoint.y) <= 5 {
                clickCount += 1
            } else {
                clickCount = 1
            }
            lastDownTime = now; lastDownPoint = p; lastDownButton = button
            e.setIntegerValueField(.mouseEventClickState, value: Int64(clickCount))
        } else if isUp {
            e.setIntegerValueField(.mouseEventClickState, value: Int64(lastDownButton == button ? clickCount : 1))
        }
        if tablet {
            e.setIntegerValueField(.mouseEventSubtype, value: Int64(CGEventMouseSubtype.tabletPoint.rawValue))
            e.setDoubleValueField(.mouseEventPressure, value: pressure)
            e.setIntegerValueField(.tabletEventPointX, value: Int64(lastRawX))
            e.setIntegerValueField(.tabletEventPointY, value: Int64(lastRawY))
            e.setDoubleValueField(.tabletEventPointPressure, value: pressure)
            e.setIntegerValueField(.tabletEventDeviceID, value: deviceID)
            e.setIntegerValueField(.tabletEventPointButtons, value: isUp ? 0 : (pressure > 0 || isDown ? 1 : 0))
        } else {
            e.setDoubleValueField(.mouseEventPressure, value: isDown ? 1 : 0)
        }
        e.post(tap: .cghidEventTap)
    }

    private func postProximity(entering: Bool) {
        guard let e = CGEvent(source: source) else { return }
        e.type = .tabletProximity
        e.location = currentLocation
        e.setIntegerValueField(.mouseEventSubtype, value: Int64(CGEventMouseSubtype.tabletProximity.rawValue))
        e.setIntegerValueField(.tabletProximityEventVendorID, value: Int64(TabletModel.vendorID))
        e.setIntegerValueField(.tabletProximityEventTabletID, value: Int64(model.productID))
        e.setIntegerValueField(.tabletProximityEventPointerID, value: tool == .eraser ? 2 : 1)
        e.setIntegerValueField(.tabletProximityEventDeviceID, value: deviceID)
        e.setIntegerValueField(.tabletProximityEventSystemTabletID, value: 1)
        e.setIntegerValueField(.tabletProximityEventVendorPointerType, value: tool == .eraser ? 0x080A : 0x0802)
        e.setIntegerValueField(.tabletProximityEventVendorPointerSerialNumber, value: pointerSerial)
        e.setIntegerValueField(.tabletProximityEventVendorUniqueID, value: pointerSerial)
        // Capabilities: x, y, buttons, pressure (NX_TABLET_CAPABILITY_* bits).
        e.setIntegerValueField(.tabletProximityEventCapabilityMask, value: 0x0001 | 0x0002 | 0x0040 | 0x0400)
        // NX_TABLET_POINTER_PEN = 1, NX_TABLET_POINTER_ERASER = 3.
        e.setIntegerValueField(.tabletProximityEventPointerType, value: tool == .eraser ? 3 : 1)
        e.setIntegerValueField(.tabletProximityEventEnterProximity, value: entering ? 1 : 0)
        e.post(tap: .cghidEventTap)
    }

    private func postKeystroke(_ key: String, modifiers: [String]) {
        guard let code = KeyCodes.code(for: key) else { return }
        let flags = CGEventFlags(rawValue: KeyCodes.flags(for: modifiers))
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { continue }
            e.flags = flags
            e.post(tap: .cghidEventTap)
        }
    }

    private func clampToDisplays(_ p: CGPoint) -> CGPoint {
        let rects = Displays.activeBounds()
        if rects.contains(where: { $0.contains(p) }) { return p }
        // Clamp to the nearest display.
        guard let nearest = rects.min(by: { distance(p, $0) < distance(p, $1) }) else { return p }
        return CGPoint(x: min(max(p.x, nearest.minX), nearest.maxX - 1),
                       y: min(max(p.y, nearest.minY), nearest.maxY - 1))
    }

    private func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX)
        let dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return hypot(dx, dy)
    }
}

enum Displays {
    static func activeIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        // Main display first, so index 0 is always the main display.
        let main = CGMainDisplayID()
        return ids.sorted { a, b in a == main ? true : (b == main ? false : a < b) }
    }

    static func activeBounds() -> [CGRect] { activeIDs().map { CGDisplayBounds($0) } }

    /// nil = union of all displays.
    static func target(index: Int?) -> CGRect {
        let rects = activeBounds()
        if let i = index, rects.indices.contains(i) { return rects[i] }
        return rects.reduce(CGRect.null) { $0.union($1) }
    }

    static func name(_ id: CGDirectDisplayID) -> String {
        if let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }) { return screen.localizedName }
        return "Display \(id)"
    }
}
