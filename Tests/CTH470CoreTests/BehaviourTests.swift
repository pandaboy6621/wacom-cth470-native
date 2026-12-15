import CoreGraphics
import Foundation
import Testing
@testable import CTH470Core

@Suite struct AreaMapperTests {
    let screen = CGRect(x: 0, y: 0, width: 1600, height: 1000) // same 1.6 aspect as the tablet

    @Test func cornersMapToCorners() {
        let m = AreaMapper(model: .cth470, screen: screen, keepAspectRatio: true, leftHanded: false)
        #expect(m.map(x: 0, y: 0) == CGPoint(x: 0, y: 0))
        #expect(m.map(x: 14720, y: 9200) == CGPoint(x: 1599, y: 999))
        #expect(m.map(x: 7360, y: 4600) == CGPoint(x: 799.5, y: 499.5))
    }

    @Test func keepAspectTrimsTabletHeightForWideScreens() {
        let wide = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let m = AreaMapper(model: .cth470, screen: wide, keepAspectRatio: true, leftHanded: false)
        #expect(abs(m.activeArea.height - 14720.0 / (1920.0 / 1080.0)) < 0.001)
        #expect(m.activeArea.width == 14720)
        #expect(m.map(x: 14720, y: 9200) == CGPoint(x: 1919, y: 1079), "below the active area clamps to the bottom edge")
    }

    @Test func stretchWithoutAspect() {
        let wide = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let m = AreaMapper(model: .cth470, screen: wide, keepAspectRatio: false, leftHanded: false)
        #expect(m.activeArea.size == CGSize(width: 14720, height: 9200))
    }

    @Test func leftHandedRotates180() {
        let m = AreaMapper(model: .cth470, screen: screen, keepAspectRatio: true, leftHanded: true)
        #expect(m.map(x: 0, y: 0) == CGPoint(x: 1599, y: 999))
        #expect(m.map(x: 14720, y: 9200) == CGPoint(x: 0, y: 0))
    }

    @Test func secondDisplayOffset() {
        let right = CGRect(x: 1600, y: -200, width: 1600, height: 1000)
        let m = AreaMapper(model: .cth470, screen: right, keepAspectRatio: true, leftHanded: false)
        #expect(m.map(x: 0, y: 0) == CGPoint(x: 1600, y: -200))
    }

    @Test func pressureCurve() {
        #expect(normalizedPressure(0, model: .cth470, curve: 1) == 0)
        #expect(normalizedPressure(1023, model: .cth470, curve: 1) == 1)
        #expect(abs(normalizedPressure(1023 / 2, model: .cth470, curve: 2) - 0.2495) < 0.001)
        #expect(normalizedPressure(5000, model: .cth470, curve: 1) == 1)
    }
}

@Suite struct GestureEngineTests {
    var g = GestureEngine()

    func f(_ id: Int, _ x: Int, _ y: Int) -> TouchContact { TouchContact(id: id, x: x, y: y, area: 10) }

    @Test mutating func oneFingerMovesPointer() {
        #expect(g.update(contacts: [f(2, 1000, 1000)], penInRange: false, time: 0).isEmpty)
        let a = g.update(contacts: [f(2, 1100, 950)], penInRange: false, time: 0.05)
        #expect(a == [.moveCursor(dx: 60, dy: -30)])
    }

    @Test mutating func quickTapIsLeftClick() {
        _ = g.update(contacts: [f(2, 1000, 1000)], penInRange: false, time: 0)
        _ = g.update(contacts: [f(2, 1010, 1005)], penInRange: false, time: 0.05)
        #expect(g.update(contacts: [], penInRange: false, time: 0.1).contains(.click(.left)))
    }

    @Test mutating func slowOrMovingTouchIsNotAClick() {
        _ = g.update(contacts: [f(2, 1000, 1000)], penInRange: false, time: 0)
        #expect(!g.update(contacts: [], penInRange: false, time: 0.6).contains(.click(.left)))

        _ = g.update(contacts: [f(2, 1000, 1000)], penInRange: false, time: 1)
        _ = g.update(contacts: [f(2, 1300, 1000)], penInRange: false, time: 1.05)
        #expect(!g.update(contacts: [], penInRange: false, time: 1.1).contains(.click(.left)))
    }

    @Test mutating func tapToClickCanBeOff() {
        g.settings.tapToClick = false
        _ = g.update(contacts: [f(2, 1000, 1000)], penInRange: false, time: 0)
        #expect(g.update(contacts: [], penInRange: false, time: 0.05).isEmpty)
    }

    @Test mutating func twoFingerTapIsRightClick() {
        _ = g.update(contacts: [f(2, 1000, 1000)], penInRange: false, time: 0)
        _ = g.update(contacts: [f(2, 1000, 1000), f(3, 1400, 1000)], penInRange: false, time: 0.02)
        _ = g.update(contacts: [f(3, 1400, 1000)], penInRange: false, time: 0.1)
        #expect(g.update(contacts: [], penInRange: false, time: 0.12).contains(.click(.right)))
    }

    @Test mutating func twoFingerScroll() {
        _ = g.update(contacts: [f(2, 1000, 1000), f(3, 1400, 1000)], penInRange: false, time: 0)
        let began = g.update(contacts: [f(2, 1000, 1100), f(3, 1400, 1100)], penInRange: false, time: 0.05)
        #expect(began == [.scroll(dx: 0, dy: 35, phase: .began)])
        let changed = g.update(contacts: [f(2, 1000, 1200), f(3, 1400, 1200)], penInRange: false, time: 0.1)
        #expect(changed == [.scroll(dx: 0, dy: 35, phase: .changed)])
        let end = g.update(contacts: [], penInRange: false, time: 0.6)
        #expect(end == [.scroll(dx: 0, dy: 0, phase: .ended)], "a scroll is never also a right-click")
    }

    @Test mutating func traditionalScrollingInvertsDirection() {
        g.settings.naturalScrolling = false
        _ = g.update(contacts: [f(2, 1000, 1000), f(3, 1400, 1000)], penInRange: false, time: 0)
        let a = g.update(contacts: [f(2, 1000, 1100), f(3, 1400, 1100)], penInRange: false, time: 0.05)
        #expect(a == [.scroll(dx: -0.0, dy: -35, phase: .began)])
    }

    @Test mutating func pinchZooms() {
        _ = g.update(contacts: [f(2, 1000, 1000), f(3, 1400, 1000)], penInRange: false, time: 0)
        let a = g.update(contacts: [f(2, 900, 1000), f(3, 1500, 1000)], penInRange: false, time: 0.05)
        guard case let .zoom(m, .began)? = a.first else { Issue.record("expected zoom began, got \(a)"); return }
        #expect(m > 0)
        let b = g.update(contacts: [f(2, 950, 1000), f(3, 1450, 1000)], penInRange: false, time: 0.1)
        guard case let .zoom(m2, .changed)? = b.first else { Issue.record("expected zoom changed, got \(b)"); return }
        #expect(m2 < 0)
        #expect(g.update(contacts: [], penInRange: false, time: 0.6) == [.zoom(0, phase: .ended)])
    }

    @Test mutating func addingAFingerDoesNotJumpThePointer() {
        _ = g.update(contacts: [f(2, 1000, 1000)], penInRange: false, time: 0)
        let a = g.update(contacts: [f(2, 1000, 1000), f(3, 3000, 3000)], penInRange: false, time: 0.3)
        #expect(!a.contains { if case .moveCursor = $0 { return true }; return false })
    }

    @Test mutating func palmRejection() {
        // Pen comes into range while a palm is on the tablet.
        _ = g.penUpdate(inRange: true, time: 0)
        #expect(g.update(contacts: [f(2, 1000, 1000)], penInRange: true, time: 0.1).isEmpty)
        // Pen leaves, palm still down and moving: still ignored.
        #expect(g.penUpdate(inRange: false, time: 0.2).isEmpty)
        #expect(g.update(contacts: [f(2, 1300, 1000)], penInRange: false, time: 0.3).isEmpty)
        // Palm lifts too soon after the pen left: still within grace, no click.
        #expect(g.update(contacts: [], penInRange: false, time: 0.35).isEmpty)
        // Later, a deliberate tap works again.
        _ = g.update(contacts: [], penInRange: false, time: 1.0)
        _ = g.update(contacts: [f(2, 500, 500)], penInRange: false, time: 1.1)
        #expect(g.update(contacts: [], penInRange: false, time: 1.15).contains(.click(.left)))
    }

    @Test mutating func penArrivingEndsAScroll() {
        _ = g.update(contacts: [f(2, 1000, 1000), f(3, 1400, 1000)], penInRange: false, time: 0)
        _ = g.update(contacts: [f(2, 1000, 1100), f(3, 1400, 1100)], penInRange: false, time: 0.05)
        #expect(g.penUpdate(inRange: true, time: 0.1) == [.scroll(dx: 0, dy: 0, phase: .ended)])
    }
}

@Suite struct PenEventPlannerTests {
    var planner = PenEventPlanner()
    var decoder = PenDecoder(model: .cth470)
    let mapper = AreaMapper(model: .cth470, screen: CGRect(x: 0, y: 0, width: 1600, height: 1000),
                            keepAspectRatio: true, leftHanded: false)
    var config = DriverConfig()

    mutating func feed(_ packet: [UInt8]) -> [PenOutput] {
        planner.update(decoder.decode(packet)!, mapper: mapper, config: config)
    }

    @Test mutating func strokeLifecycle() {
        let hover = feed(Packet.pen(Packet.hovering, x: 7360, y: 4600))
        #expect(hover == [.proximity(entering: true, tool: .pen), .move(CGPoint(x: 799.5, y: 499.5), pressure: 0, held: nil)])

        let down = feed(Packet.pen(Packet.hovering | Packet.tip, x: 7360, y: 4600, pressure: 1023))
        #expect(down == [.move(CGPoint(x: 799.5, y: 499.5), pressure: 1, held: nil),
                         .button(.left, down: true, at: CGPoint(x: 799.5, y: 499.5), pressure: 1)])

        let drag = feed(Packet.pen(Packet.hovering | Packet.tip, x: 0, y: 0, pressure: 1023))
        #expect(drag == [.move(.zero, pressure: 1, held: .left)])

        let up = feed(Packet.pen(Packet.hovering, x: 0, y: 0))
        #expect(up == [.move(.zero, pressure: 0, held: .left), .button(.left, down: false, at: .zero, pressure: 0)])

        let away = feed(Packet.pen(0))
        #expect(away == [.proximity(entering: false, tool: .pen)])
    }

    @Test mutating func liftingOutOfRangeReleasesEverything() {
        _ = feed(Packet.pen(Packet.hovering | Packet.tip | Packet.side1, x: 100, y: 100, pressure: 500))
        let out = feed(Packet.pen(0))
        #expect(out.filter { if case .button(_, false, _, _) = $0 { return true }; return false }.count == 2)
        #expect(out.last == .proximity(entering: false, tool: .pen))
    }

    @Test mutating func sideSwitchRightClick() {
        _ = feed(Packet.pen(Packet.hovering, x: 100, y: 100))
        let down = feed(Packet.pen(Packet.hovering | Packet.side1, x: 100, y: 100))
        #expect(down.contains { if case .button(.right, true, _, _) = $0 { return true }; return false })
        let up = feed(Packet.pen(Packet.hovering, x: 100, y: 100))
        #expect(up.contains { if case .button(.right, false, _, _) = $0 { return true }; return false })
    }

    @Test mutating func sideSwitchKeystrokeFiresOnPressOnly() {
        config.penButton2 = .keystroke("z", ["cmd"])
        _ = feed(Packet.pen(Packet.hovering, x: 100, y: 100))
        #expect(feed(Packet.pen(Packet.hovering | Packet.side2, x: 100, y: 100)) == [.keystroke(key: "z", modifiers: ["cmd"])])
        #expect(feed(Packet.pen(Packet.hovering, x: 100, y: 100)).isEmpty)
    }

    @Test mutating func flippingToEraserReentersProximity() {
        _ = feed(Packet.pen(Packet.hovering, x: 100, y: 100))
        let out = feed(Packet.pen(Packet.hovering | Packet.eraser, x: 100, y: 100))
        #expect(out.prefix(2) == [.proximity(entering: false, tool: .pen), .proximity(entering: true, tool: .eraser)])
    }

    @Test mutating func pressureCurveApplies() {
        config.pressureCurve = 2
        _ = feed(Packet.pen(Packet.hovering, x: 100, y: 100))
        let out = feed(Packet.pen(Packet.hovering | Packet.tip, x: 100, y: 100, pressure: 512))
        guard case let .button(.left, true, _, p)? = out.last else { Issue.record("no tip down in \(out)"); return }
        #expect(abs(p - 0.2505) < 0.001)
    }
}

@Suite struct ConfigTests {
    @Test func partialJSONKeepsDefaults() throws {
        let json = #"{"leftHanded": true, "padButtons": {"back": {"type": "keystroke", "key": "z", "modifiers": ["cmd"]}}}"#
        let c = try JSONDecoder().decode(DriverConfig.self, from: Data(json.utf8))
        #expect(c.leftHanded)
        #expect(c.keepAspectRatio && c.touchEnabled && c.pointerSpeed == 0.6)
        #expect(c.action(for: .back) == .keystroke("z", ["cmd"]))
        #expect(c.action(for: .left) == .leftClick, "unlisted pad buttons keep defaults")
    }

    @Test func roundTrip() throws {
        var c = DriverConfig()
        c.displayIndex = 1
        c.penButton1 = .doubleClick
        c.scrollSpeed = 0.5
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cth470d-test-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try c.save(to: url)
        #expect(try DriverConfig.load(from: url) == c)
    }

    @Test func missingFileMeansDefaults() throws {
        let url = URL(fileURLWithPath: "/nonexistent/cth470d.json")
        #expect(try DriverConfig.load(from: url) == DriverConfig())
    }

    @Test func keyCodes() {
        #expect(KeyCodes.code(for: "z") == 0x06)
        #expect(KeyCodes.code(for: "F5") == 0x60)
        #expect(KeyCodes.code(for: "[") == 0x21)
        #expect(KeyCodes.code(for: "nope") == nil)
        #expect(KeyCodes.flags(for: ["cmd", "shift"]) == 0x0012_0000)
    }
}
