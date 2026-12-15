import AppKit
import CTH470Core
import Foundation
import IOKit.hid

/// Wires raw reports → decoders → planners → EventPoster.
final class Driver {
    private(set) var config: DriverConfig
    let tablet = HIDTablet()
    let poster = EventPoster()

    private var pen = PenDecoder(model: .cth470)
    private var touch = TouchDecoder()
    private var penPlanner = PenEventPlanner()
    private var gestures = GestureEngine()
    private var mapper: AreaMapper
    private var padState = PadButtons()
    private var dumpMode: Bool

    var onStatusChange: (() -> Void)?
    var log: (String) -> Void

    init(dumpMode: Bool, log: @escaping (String) -> Void) {
        self.dumpMode = dumpMode
        self.log = log
        var loaded = DriverConfig()
        do { loaded = try DriverConfig.load() } catch { log("Config error, using defaults: \(error)") }
        config = loaded
        mapper = AreaMapper(model: .cth470, screen: Displays.target(index: loaded.displayIndex),
                            keepAspectRatio: loaded.keepAspectRatio, leftHanded: loaded.leftHanded)
        gestures.settings = loaded.gestureSettings
    }

    func start() {
        tablet.log = log
        tablet.onConnectionChange = { [weak self] model in
            guard let self else { return }
            if let model { self.setModel(model) }
            self.touch.reset()
            self.onStatusChange?()
        }
        tablet.onReport = { [weak self] model, bytes in self?.handle(model: model, bytes: bytes) }
        tablet.start()
    }

    func updateConfig(_ change: (inout DriverConfig) -> Void) {
        change(&config)
        do { try config.save() } catch { log("Could not save config: \(error)") }
        applyConfig()
    }

    func reloadConfig() {
        do { config = try DriverConfig.load() } catch { log("Config error, keeping previous settings: \(error)") }
        applyConfig()
    }

    private func applyConfig() {
        gestures.settings = config.gestureSettings
        rebuildMapper()
        onStatusChange?()
    }

    private func setModel(_ m: TabletModel) {
        pen = PenDecoder(model: m)
        poster.setModel(m)
        rebuildMapper(model: m)
    }

    func rebuildMapper(model: TabletModel? = nil) {
        mapper = AreaMapper(model: model ?? mapper.model, screen: Displays.target(index: config.displayIndex),
                            keepAspectRatio: config.keepAspectRatio, leftHanded: config.leftHanded)
    }

    private func handle(model: TabletModel, bytes: [UInt8]) {
        let now = ProcessInfo.processInfo.systemUptime
        switch BambooProtocol.classify(length: bytes.count) {
        case .pen:
            guard let s = pen.decode(bytes) else { return dump("pen?", bytes, nil) }
            if dumpMode { return dump("pen", bytes, describe(s)) }
            if s.inRange && !penPlanner.isInRange { rebuildMapper() } // displays may have changed
            poster.noteRaw(x: s.x, y: s.y)
            for g in gestures.penUpdate(inRange: s.inRange, time: now) { poster.post(g) }
            for o in penPlanner.update(s, mapper: mapper, config: config) { poster.post(o) }
        case .touch:
            guard let f = touch.decode(bytes) else { return dump("touch?", bytes, nil) }
            if dumpMode { return dump("touch", bytes, describe(f)) }
            if let b = f.buttons { handlePad(b) }
            if f.touchChanged && config.touchEnabled {
                for g in gestures.update(contacts: f.contacts, penInRange: penPlanner.isInRange, time: now) {
                    poster.post(g)
                }
            }
        case .unknown:
            dump("unknown", bytes, nil)
        }
    }

    private func handlePad(_ now: PadButtons) {
        for (_, b) in PadButtons.allNamed {
            let was = padState.contains(b), isDown = now.contains(b)
            if was != isDown { poster.pad(config.action(for: b), down: isDown) }
        }
        padState = now
    }

    // MARK: - Dump mode

    private func dump(_ kind: String, _ bytes: [UInt8], _ decoded: String?) {
        guard dumpMode else { return }
        let hex = bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
        log("[\(kind) \(bytes.count)B] \(hex)" + (decoded.map { "\n    → \($0)" } ?? ""))
    }

    private func describe(_ s: PenState) -> String {
        "range=\(s.inRange) prox=\(s.inProximity) tool=\(s.tool) tip=\(s.tip) b1=\(s.button1) b2=\(s.button2) x=\(s.x) y=\(s.y) p=\(s.pressure) dist=\(s.distance)"
    }

    private func describe(_ f: TouchFrame) -> String {
        let cs = f.contacts.map { "#\($0.id)(\($0.x),\($0.y) a\($0.area))" }.joined(separator: " ")
        let names = f.buttons.map { b in PadButtons.allNamed.filter { b.contains($0.button) }.map(\.name) }
        return "fingers=\(f.contacts.count) \(cs)" + (names.map { " buttons=\($0)" } ?? "")
    }
}

enum Permissions {
    static var inputMonitoring: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }
    static var postEvents: Bool { CGPreflightPostEventAccess() }

    /// Dump mode only reads the tablet, so it doesn't ask for Accessibility.
    static func request(postEvents wantPost: Bool = true) {
        if !inputMonitoring { IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }
        if wantPost && !postEvents { CGRequestPostEventAccess() }
    }

    static func openSettings() {
        let pane = !inputMonitoring ? "Privacy_ListenEvent" : "Privacy_Accessibility"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
