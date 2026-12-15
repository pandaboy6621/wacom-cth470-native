import Foundation

/// What a pen side switch or ExpressKey does.
/// JSON: {"type": "rightClick"} or {"type": "keystroke", "key": "z", "modifiers": ["cmd"]}
public struct ButtonAction: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case none, leftClick, rightClick, middleClick, doubleClick, keystroke
    }
    public var type: Kind
    public var key: String?
    public var modifiers: [String]?

    public init(type: Kind, key: String? = nil, modifiers: [String]? = nil) {
        self.type = type; self.key = key; self.modifiers = modifiers
    }

    public static let none = ButtonAction(type: .none)
    public static let leftClick = ButtonAction(type: .leftClick)
    public static let rightClick = ButtonAction(type: .rightClick)
    public static let middleClick = ButtonAction(type: .middleClick)
    public static let doubleClick = ButtonAction(type: .doubleClick)
    public static func keystroke(_ key: String, _ modifiers: [String] = []) -> ButtonAction {
        ButtonAction(type: .keystroke, key: key, modifiers: modifiers)
    }

    /// The mouse button this action holds down, if it's a plain click.
    public var mouseButton: MouseButton? {
        switch type {
        case .leftClick: return .left
        case .rightClick: return .right
        case .middleClick: return .middle
        default: return nil
        }
    }
}

public struct DriverConfig: Codable, Equatable, Sendable {
    /// nil = all displays as one area; otherwise the index in the active display list (0 = main).
    public var displayIndex: Int? = nil
    public var keepAspectRatio = true
    public var leftHanded = false
    /// 1.0 = linear. Below 1 = softer (less force for full pressure), above 1 = firmer.
    public var pressureCurve = 1.0

    public var penButton1: ButtonAction = .rightClick   // lower side switch
    public var penButton2: ButtonAction = .middleClick  // upper side switch

    public var touchEnabled = true
    public var tapToClick = true
    public var pinchToZoom = true
    public var naturalScrolling = true
    public var pointerSpeed = 0.6
    public var scrollSpeed = 0.35

    /// ExpressKeys by name: "back", "forward", "left", "right" (see PadButtons).
    public var padButtons: [String: ButtonAction] = [
        "back": .keystroke("[", ["cmd"]),
        "forward": .keystroke("]", ["cmd"]),
        "left": .leftClick,
        "right": .rightClick,
    ]

    public init() {}

    enum CodingKeys: String, CodingKey {
        case displayIndex, keepAspectRatio, leftHanded, pressureCurve, penButton1, penButton2
        case touchEnabled, tapToClick, pinchToZoom, naturalScrolling, pointerSpeed, scrollSpeed, padButtons
    }

    /// Any missing key keeps its default, so a hand-edited file can be partial.
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        displayIndex = try c.decodeIfPresent(Int.self, forKey: .displayIndex)
        keepAspectRatio = try c.decodeIfPresent(Bool.self, forKey: .keepAspectRatio) ?? keepAspectRatio
        leftHanded = try c.decodeIfPresent(Bool.self, forKey: .leftHanded) ?? leftHanded
        pressureCurve = try c.decodeIfPresent(Double.self, forKey: .pressureCurve) ?? pressureCurve
        penButton1 = try c.decodeIfPresent(ButtonAction.self, forKey: .penButton1) ?? penButton1
        penButton2 = try c.decodeIfPresent(ButtonAction.self, forKey: .penButton2) ?? penButton2
        touchEnabled = try c.decodeIfPresent(Bool.self, forKey: .touchEnabled) ?? touchEnabled
        tapToClick = try c.decodeIfPresent(Bool.self, forKey: .tapToClick) ?? tapToClick
        pinchToZoom = try c.decodeIfPresent(Bool.self, forKey: .pinchToZoom) ?? pinchToZoom
        naturalScrolling = try c.decodeIfPresent(Bool.self, forKey: .naturalScrolling) ?? naturalScrolling
        pointerSpeed = try c.decodeIfPresent(Double.self, forKey: .pointerSpeed) ?? pointerSpeed
        scrollSpeed = try c.decodeIfPresent(Double.self, forKey: .scrollSpeed) ?? scrollSpeed
        if let pads = try c.decodeIfPresent([String: ButtonAction].self, forKey: .padButtons) {
            padButtons.merge(pads) { _, new in new }
        }
    }

    public var gestureSettings: GestureSettings {
        var g = GestureSettings()
        g.tapToClick = tapToClick
        g.pinchToZoom = pinchToZoom
        g.naturalScrolling = naturalScrolling
        g.pointerSpeed = pointerSpeed
        g.scrollSpeed = scrollSpeed
        return g
    }

    public func action(for pad: PadButtons) -> ButtonAction {
        guard let name = PadButtons.allNamed.first(where: { $0.button == pad })?.name else { return .none }
        return padButtons[name] ?? .none
    }

    // MARK: - Files

    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/cth470d/config.json")
    }

    public static func load(from url: URL = defaultURL) throws -> DriverConfig {
        guard FileManager.default.fileExists(atPath: url.path) else { return DriverConfig() }
        return try JSONDecoder().decode(DriverConfig.self, from: Data(contentsOf: url))
    }

    public func save(to url: URL = defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(self).write(to: url, options: .atomic)
    }
}

/// Key names usable in keystroke actions → macOS virtual key codes (Carbon kVK_*).
public enum KeyCodes {
    public static let table: [String: UInt16] = {
        var t: [String: UInt16] = [
            "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05, "z": 0x06, "x": 0x07,
            "c": 0x08, "v": 0x09, "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F, "y": 0x10,
            "t": 0x11, "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "6": 0x16, "5": 0x17, "=": 0x18,
            "9": 0x19, "7": 0x1A, "-": 0x1B, "8": 0x1C, "0": 0x1D, "]": 0x1E, "o": 0x1F, "u": 0x20,
            "[": 0x21, "i": 0x22, "p": 0x23, "l": 0x25, "j": 0x26, "'": 0x27, "k": 0x28, ";": 0x29,
            "\\": 0x2A, ",": 0x2B, "/": 0x2C, "n": 0x2D, "m": 0x2E, ".": 0x2F, "`": 0x32,
            "return": 0x24, "tab": 0x30, "space": 0x31, "delete": 0x33, "escape": 0x35,
            "forwarddelete": 0x75, "home": 0x73, "end": 0x77, "pageup": 0x74, "pagedown": 0x79,
            "left": 0x7B, "right": 0x7C, "down": 0x7D, "up": 0x7E,
        ]
        let fkeys: [UInt16] = [0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D, 0x67, 0x6F]
        for (i, code) in fkeys.enumerated() { t["f\(i + 1)"] = code }
        return t
    }()

    public static func code(for key: String) -> UInt16? { table[key.lowercased()] }

    /// Modifier names → CGEventFlags raw values.
    public static func flags(for modifiers: [String]) -> UInt64 {
        var f: UInt64 = 0
        for m in modifiers {
            switch m.lowercased() {
            case "cmd", "command": f |= 0x0010_0000
            case "shift": f |= 0x0002_0000
            case "option", "alt", "opt": f |= 0x0008_0000
            case "control", "ctrl": f |= 0x0004_0000
            default: break
            }
        }
        return f
    }
}
