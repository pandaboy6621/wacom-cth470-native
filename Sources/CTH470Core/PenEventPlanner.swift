import CoreGraphics
import Foundation

/// What the pen layer wants posted. The app turns these into tablet-flavoured CGEvents.
public enum PenOutput: Equatable, Sendable {
    /// Tablet proximity event (tells apps a pen/eraser arrived or left).
    case proximity(entering: Bool, tool: PenTool)
    /// Pointer moved. `held` is the mouse button being dragged, if any.
    case move(CGPoint, pressure: Double, held: MouseButton?)
    case button(MouseButton, down: Bool, at: CGPoint, pressure: Double)
    case doubleClick(at: CGPoint)
    case keystroke(key: String, modifiers: [String])
}

/// Turns successive PenStates into PenOutputs: proximity enter/exit, tip as the
/// left button, side switches per config, and releases anything held when the pen leaves.
public struct PenEventPlanner: Sendable {
    private var wasInRange = false
    private var tool: PenTool = .pen
    private var tip = false
    private var side1 = false
    private var side2 = false
    private var held: [MouseButton] = []   // in press order
    private var lastPoint: CGPoint?
    private var lastPressure = -1.0

    public init() {}

    public var isInRange: Bool { wasInRange }

    public mutating func update(_ s: PenState, mapper: AreaMapper, config: DriverConfig) -> [PenOutput] {
        var out: [PenOutput] = []

        if !s.inRange {
            if wasInRange { out += leave() }
            return out
        }

        if wasInRange && s.tool != tool {
            out += leave()              // pen flipped to eraser (or back) without leaving range
        }
        if !wasInRange {
            wasInRange = true
            tool = s.tool
            out.append(.proximity(entering: true, tool: tool))
        }

        let point = s.inProximity ? mapper.map(x: s.x, y: s.y) : (lastPoint ?? mapper.map(x: s.x, y: s.y))
        let pressure = s.tip ? normalizedPressure(s.pressure, model: mapper.model, curve: config.pressureCurve) : 0

        if s.inProximity && (point != lastPoint || pressure != lastPressure) {
            out.append(.move(point, pressure: pressure, held: held.last))
            lastPoint = point
            lastPressure = pressure
        }

        // Tip = left button.
        if s.tip != tip {
            tip = s.tip
            out += press(.left, down: tip, at: point, pressure: pressure)
        }
        // Side switches.
        if s.button1 != side1 {
            side1 = s.button1
            out += sideSwitch(config.penButton1, down: side1, at: point, pressure: pressure)
        }
        if s.button2 != side2 {
            side2 = s.button2
            out += sideSwitch(config.penButton2, down: side2, at: point, pressure: pressure)
        }
        return out
    }

    private mutating func press(_ b: MouseButton, down: Bool, at p: CGPoint, pressure: Double) -> [PenOutput] {
        if down {
            guard !held.contains(b) else { return [] }
            held.append(b)
        } else {
            guard let i = held.firstIndex(of: b) else { return [] }
            held.remove(at: i)
        }
        return [.button(b, down: down, at: p, pressure: pressure)]
    }

    private mutating func sideSwitch(_ action: ButtonAction, down: Bool, at p: CGPoint, pressure: Double) -> [PenOutput] {
        if let b = action.mouseButton { return press(b, down: down, at: p, pressure: pressure) }
        guard down else { return [] }
        switch action.type {
        case .doubleClick: return [.doubleClick(at: p)]
        case .keystroke:
            guard let key = action.key else { return [] }
            return [.keystroke(key: key, modifiers: action.modifiers ?? [])]
        default: return []
        }
    }

    private mutating func leave() -> [PenOutput] {
        let p = lastPoint ?? .zero
        var out: [PenOutput] = held.reversed().map { .button($0, down: false, at: p, pressure: 0) }
        out.append(.proximity(entering: false, tool: tool))
        held.removeAll()
        tip = false; side1 = false; side2 = false
        wasInRange = false
        lastPressure = -1
        return out
    }
}
