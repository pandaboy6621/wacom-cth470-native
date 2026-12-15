@testable import CTH470Core

/// Builders for synthetic packets in the exact byte layout Linux's wacom_wac.c parses.
enum Packet {
    static let range: UInt8 = 0x80, prox: UInt8 = 0x40, ready: UInt8 = 0x20
    static let eraser: UInt8 = 0x08, side2: UInt8 = 0x04, side1: UInt8 = 0x02, tip: UInt8 = 0x01
    static let hovering: UInt8 = range | prox | ready

    /// 9-byte pen report (report ID 2 included).
    static func pen(_ status: UInt8, x: Int = 0, y: Int = 0, pressure: Int = 0, distance: Int = 31) -> [UInt8] {
        [0x02, status,
         UInt8(x & 0xFF), UInt8(x >> 8 & 0xFF),
         UInt8(y & 0xFF), UInt8(y >> 8 & 0xFF),
         UInt8(pressure & 0xFF), UInt8(pressure >> 8 & 0xFF),
         UInt8(distance)]
    }

    enum Msg {
        case finger(id: Int, down: Bool, x: Int, y: Int, area: Int = 10)
        case buttons(UInt8)

        var bytes: [UInt8] {
            switch self {
            case let .finger(id, down, x, y, area):
                return [UInt8(id), down ? 0x80 : 0x00, UInt8(x >> 4 & 0xFF), UInt8(y >> 4 & 0xFF),
                        UInt8((x & 0x0F) << 4 | (y & 0x0F)), UInt8(area), 0, 0]
            case let .buttons(b):
                return [128, b, 0, 0, 0, 0, 0, 0]
            }
        }
    }

    /// 64-byte touch report (report ID 2 included).
    static func touch(_ msgs: [Msg]) -> [UInt8] {
        var d = [UInt8](repeating: 0, count: 64)
        d[0] = 0x02
        d[1] = UInt8(msgs.count & 0x07)
        for (i, m) in msgs.enumerated() {
            d.replaceSubrange((2 + 8 * i)..<(10 + 8 * i), with: m.bytes)
        }
        return d
    }
}
