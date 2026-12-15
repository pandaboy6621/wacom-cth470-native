// Device constants for Wacom Bamboo "BAMBOO_PT" tablets, taken from Linux
// drivers/hid/wacom_wac.c (wacom_features_0xDE / 0xDF) and wacom_sys.c.

public struct TabletModel: Sendable, Equatable {
    public let name: String
    public let productID: Int
    /// Pen coordinate range (0...penMaxX, 0...penMaxY), 100 lines/mm.
    public let penMaxX: Int
    public let penMaxY: Int
    public let maxPressure: Int
    /// Hover distance range reported in pen byte 8.
    public let maxDistance: Int
    /// Touch coordinate range for 16-finger models.
    public let touchMaxX: Int
    public let touchMaxY: Int

    public static let vendorID = 0x056A

    /// CTH-470 (Bamboo Capture / Pen & Touch / Create, small): "Wacom Bamboo 16FG 4x5".
    public static let cth470 = TabletModel(
        name: "Wacom Bamboo CTH-470", productID: 0x00DE,
        penMaxX: 14720, penMaxY: 9200, maxPressure: 1023, maxDistance: 31,
        touchMaxX: 4096, touchMaxY: 4096)

    /// CTH-670 (medium) uses the same protocol, so it's supported for free.
    public static let cth670 = TabletModel(
        name: "Wacom Bamboo CTH-670", productID: 0x00DF,
        penMaxX: 21648, penMaxY: 13700, maxPressure: 1023, maxDistance: 31,
        touchMaxX: 4096, touchMaxY: 4096)

    public static let all: [TabletModel] = [.cth470, .cth670]

    public static func forProductID(_ pid: Int) -> TabletModel? {
        all.first { $0.productID == pid }
    }
}

/// Wire-level facts about the Bamboo PT protocol.
public enum BambooProtocol {
    /// Report ID used by both the pen and touch interfaces.
    public static let reportID: UInt8 = 0x02
    /// Feature report that switches the pen interface from "mouse mode" to
    /// Wacom mode (Linux: mode_report = 2, mode_value = 2).
    public static let modeSwitchFeature: [UInt8] = [0x02, 0x02]
    /// Pen packets are 9 bytes (Bamboo Fun) or 10 bytes (Bamboo Pen), report ID included.
    public static let penPacketLengths: Set<Int> = [9, 10]
    /// 16-finger touch packets are 64 bytes, report ID included.
    public static let touchPacketLength = 64

    public enum Kind: Equatable, Sendable { case pen, touch, unknown }

    /// Linux routes Bamboo packets purely by length (wacom_bpt_irq); so do we.
    public static func classify(length: Int) -> Kind {
        if penPacketLengths.contains(length) { return .pen }
        if length == touchPacketLength { return .touch }
        return .unknown
    }

    /// IOKit's input-report callback normally includes the report ID as byte 0.
    /// If a report arrives one byte short of a known length, the ID was stripped:
    /// put it back so the decoders always see Linux's `data[]` layout.
    public static func normalize(_ bytes: [UInt8], reportID: UInt32) -> [UInt8] {
        let id = UInt8(truncatingIfNeeded: reportID)
        guard id != 0 else { return bytes }
        let stripped = penPacketLengths.contains(bytes.count + 1) || bytes.count + 1 == touchPacketLength
        let alreadyHasID = classify(length: bytes.count) != .unknown && bytes.first == id
        if stripped && !alreadyHasID { return [id] + bytes }
        return bytes
    }
}
