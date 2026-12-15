// Pen packet decoder: a port of Linux wacom_bpt_pen().
//
// data[0]  report ID (0x02)
// data[1]  0x80 in range | 0x40 in proximity | 0x20 ready | 0x08 eraser
//          0x04 side switch 2 | 0x02 side switch 1 | 0x01 tip
// data[2..3] X (little endian)    data[4..5] Y (little endian)
// data[6..7] pressure (LE)        data[8]    distance (31 = far, smaller = closer)

public enum PenTool: Equatable, Sendable { case pen, eraser }

public struct PenState: Equatable, Sendable {
    /// Pen is detected above the tablet (it may be too far to report position).
    public var inRange = false
    /// Position fields are valid.
    public var inProximity = false
    public var tool: PenTool = .pen
    public var tip = false
    public var button1 = false
    public var button2 = false
    public var x = 0
    public var y = 0
    public var pressure = 0
    /// 0 = touching / closest, up to maxDistance = farthest.
    public var distance = 0

    public init() {}
}

public struct PenDecoder: Sendable {
    public let model: TabletModel
    private var last = PenState()

    public init(model: TabletModel) { self.model = model }

    /// Returns nil for packets that aren't pen reports.
    public mutating func decode(_ data: [UInt8]) -> PenState? {
        guard data.count >= 9, data[0] == BambooProtocol.reportID else { return nil }
        let status = data[1]
        let range = status & 0x80 != 0
        let prox = status & 0x40 != 0
        let ready = status & 0x20 != 0

        var s = PenState()
        s.inRange = range
        s.inProximity = prox
        // Position: only trusted while in proximity, otherwise hold the last point
        // so leaving proximity doesn't fling the cursor to (0,0).
        if prox {
            s.x = Int(UInt16(data[2]) | UInt16(data[3]) << 8)
            s.y = Int(UInt16(data[4]) | UInt16(data[5]) << 8)
            s.tool = status & 0x08 != 0 ? .eraser : .pen
        } else {
            s.x = last.x
            s.y = last.y
            s.tool = last.tool
        }
        if ready {
            s.pressure = min(Int(UInt16(data[6]) | UInt16(data[7]) << 8), model.maxPressure)
            s.tip = status & 0x01 != 0
            s.button1 = status & 0x02 != 0
            s.button2 = status & 0x04 != 0
        }
        if range {
            let raw = Int(data[8])
            s.distance = raw <= model.maxDistance ? model.maxDistance - raw : 0
        } else {
            s.distance = model.maxDistance
        }
        if !range { s.tool = .pen } // next approach starts fresh, like Linux clearing id[0]
        last = s
        return s
    }
}
