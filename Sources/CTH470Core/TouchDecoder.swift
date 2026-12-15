// Touch packet decoder: a port of Linux wacom_bpt3_touch() / wacom_bpt3_touch_msg()
// / wacom_bpt3_button_msg() for 16-finger Bamboo tablets.
//
// data[0]  report ID (0x02)
// data[1]  number of 8-byte messages that follow (low 3 bits)
// data[2 + 8*i ..< 10 + 8*i]  message i:
//   m[0] = 2...17  finger contact, id = m[0]
//          m[1] & 0x80 touching
//          X = (m[2] << 4) | (m[4] >> 4)   Y = (m[3] << 4) | (m[4] & 0x0F)
//          m[5] contact area (scaled)
//   m[0] = 128     pad buttons in m[1]
//
// A packet only carries contacts that changed, so the decoder keeps state.

public struct TouchContact: Equatable, Sendable {
    public var id: Int
    public var x: Int
    public var y: Int
    public var area: Int

    public init(id: Int, x: Int, y: Int, area: Int) {
        self.id = id; self.x = x; self.y = y; self.area = area
    }
}

/// The four ExpressKeys. Bit names follow Linux's BAMBOO_PT mapping;
/// physical order on the tablet should be confirmed with `cth470d --dump`.
public struct PadButtons: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let right   = PadButtons(rawValue: 0x01)
    public static let back    = PadButtons(rawValue: 0x02)
    public static let forward = PadButtons(rawValue: 0x04)
    public static let left    = PadButtons(rawValue: 0x08)

    public static let allNamed: [(name: String, button: PadButtons)] = [
        ("back", .back), ("forward", .forward), ("left", .left), ("right", .right),
    ]
}

public struct TouchFrame: Equatable, Sendable {
    /// Every finger currently down, sorted by id.
    public var contacts: [TouchContact]
    /// Present when the packet carried a button message.
    public var buttons: PadButtons?
    /// True when at least one finger message was in the packet.
    public var touchChanged: Bool
}

public struct TouchDecoder: Sendable {
    private var active: [Int: TouchContact] = [:]

    public init() {}

    public mutating func reset() { active.removeAll() }

    /// Returns nil for packets that aren't touch reports.
    public mutating func decode(_ data: [UInt8]) -> TouchFrame? {
        guard data.count >= 2, data[0] == BambooProtocol.reportID else { return nil }
        let count = Int(data[1] & 0x07)
        var buttons: PadButtons?
        var changed = false

        for i in 0..<count {
            let off = 8 * i + 2
            guard off + 8 <= data.count else { break }
            let m = data[off..<(off + 8)].map { $0 }
            let id = Int(m[0])
            if (2...17).contains(id) {
                changed = true
                if m[1] & 0x80 != 0 {
                    let x = Int(m[2]) << 4 | Int(m[4] >> 4)
                    let y = Int(m[3]) << 4 | Int(m[4] & 0x0F)
                    active[id] = TouchContact(id: id, x: x, y: y, area: Int(m[5]))
                } else {
                    active[id] = nil
                }
            } else if id == 128 {
                buttons = PadButtons(rawValue: m[1] & 0x0F)
            }
        }
        let contacts = active.values.sorted { $0.id < $1.id }
        return TouchFrame(contacts: contacts, buttons: buttons, touchChanged: changed)
    }
}
