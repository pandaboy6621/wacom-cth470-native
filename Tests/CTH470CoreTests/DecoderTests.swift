import Testing
@testable import CTH470Core

@Suite struct ProtocolTests {
    @Test func classifiesByLength() {
        #expect(BambooProtocol.classify(length: 9) == .pen)
        #expect(BambooProtocol.classify(length: 10) == .pen)
        #expect(BambooProtocol.classify(length: 64) == .touch)
        #expect(BambooProtocol.classify(length: 20) == .unknown)
    }

    @Test func normalizeKeepsReportsThatHaveTheID() {
        let p = Packet.pen(Packet.hovering, x: 5)
        #expect(BambooProtocol.normalize(p, reportID: 2) == p)
        let t = Packet.touch([.finger(id: 2, down: true, x: 1, y: 1)])
        #expect(BambooProtocol.normalize(t, reportID: 2) == t)
    }

    @Test func normalizeRestoresAStrippedID() {
        let p = Packet.pen(Packet.hovering, x: 300, y: 400)
        #expect(BambooProtocol.normalize(Array(p.dropFirst()), reportID: 2) == p)
        let t = Packet.touch([.finger(id: 3, down: true, x: 100, y: 200)])
        #expect(BambooProtocol.normalize(Array(t.dropFirst()), reportID: 2) == t)
    }

    @Test func knowsTheCTH470() {
        #expect(TabletModel.forProductID(0x00DE) == .cth470)
        #expect(TabletModel.forProductID(0x00DF) == .cth670)
        #expect(TabletModel.forProductID(0x0302) == nil)
        #expect(TabletModel.vendorID == 0x056A)
    }
}

@Suite struct PenDecoderTests {
    var d = PenDecoder(model: .cth470)

    mutating func dec(_ p: [UInt8]) throws -> PenState {
        let r = d.decode(p)
        return try #require(r)
    }

    @Test mutating func outOfRange() throws {
        let s = try dec(Packet.pen(0))
        #expect(!s.inRange && !s.inProximity && !s.tip)
        #expect(s.distance == 31)
    }

    @Test mutating func hovering() throws {
        let s = try dec(Packet.pen(Packet.hovering, x: 14720, y: 9200, pressure: 0, distance: 20))
        #expect(s.inRange && s.inProximity)
        #expect(s.x == 14720 && s.y == 9200)
        #expect(s.distance == 11)
        #expect(!s.tip && s.pressure == 0 && s.tool == .pen)
    }

    @Test mutating func tipWithPressureAndSideSwitch() throws {
        let s = try dec(Packet.pen(Packet.hovering | Packet.tip | Packet.side1, x: 7000, y: 4000, pressure: 512, distance: 40))
        #expect(s.tip && s.button1 && !s.button2)
        #expect(s.pressure == 512)
        #expect(s.distance == 0, "distance byte beyond max means touching")
    }

    @Test mutating func eraser() throws {
        let s = try dec(Packet.pen(Packet.hovering | Packet.eraser | Packet.tip, x: 10, y: 10, pressure: 100))
        #expect(s.tool == .eraser && s.tip)
    }

    @Test mutating func notReadyMeansNoTipOrPressure() throws {
        let s = try dec(Packet.pen(Packet.range | Packet.prox | Packet.tip, x: 10, y: 10, pressure: 900))
        #expect(!s.tip && s.pressure == 0)
    }

    @Test mutating func leavingProximityHoldsLastPosition() throws {
        _ = d.decode(Packet.pen(Packet.hovering, x: 1234, y: 5678))
        let s = try dec(Packet.pen(Packet.range, x: 0, y: 0))
        #expect(s.inRange && !s.inProximity)
        #expect(s.x == 1234 && s.y == 5678)
    }

    @Test mutating func pressureIsClamped() throws {
        let s = try dec(Packet.pen(Packet.hovering | Packet.tip, pressure: 4000))
        #expect(s.pressure == 1023)
    }

    @Test mutating func rejectsOtherReports() {
        var bad = Packet.pen(Packet.hovering)
        bad[0] = 0x01
        #expect(d.decode(bad) == nil)
        #expect(d.decode([0x02, 0xE0, 0, 0]) == nil)
    }
}

@Suite struct TouchDecoderTests {
    var d = TouchDecoder()

    mutating func dec(_ p: [UInt8]) throws -> TouchFrame {
        let r = d.decode(p)
        return try #require(r)
    }

    @Test mutating func oneFinger() throws {
        let f = try dec(Packet.touch([.finger(id: 2, down: true, x: 1234, y: 3021, area: 17)]))
        #expect(f.contacts == [TouchContact(id: 2, x: 1234, y: 3021, area: 17)])
        #expect(f.touchChanged && f.buttons == nil)
    }

    @Test mutating func extremesDecode() throws {
        let f = try dec(Packet.touch([.finger(id: 17, down: true, x: 4095, y: 0)]))
        #expect(f.contacts.first?.x == 4095 && f.contacts.first?.y == 0)
    }

    @Test mutating func contactsPersistAcrossPacketsUntilLifted() throws {
        _ = d.decode(Packet.touch([.finger(id: 2, down: true, x: 100, y: 100)]))
        var f = try dec(Packet.touch([.finger(id: 3, down: true, x: 900, y: 900)]))
        #expect(f.contacts.map(\.id) == [2, 3])
        f = try dec(Packet.touch([.finger(id: 2, down: false, x: 0, y: 0)]))
        #expect(f.contacts.map(\.id) == [3])
        f = try dec(Packet.touch([.finger(id: 3, down: true, x: 950, y: 910)]))
        #expect(f.contacts == [TouchContact(id: 3, x: 950, y: 910, area: 10)])
    }

    @Test mutating func padButtons() throws {
        let f = try dec(Packet.touch([.buttons(0x05)]))
        #expect(f.buttons == [.right, .forward])
        #expect(!f.touchChanged)
    }

    @Test mutating func fingersAndButtonsInOnePacket() throws {
        let f = try dec(Packet.touch([.finger(id: 4, down: true, x: 50, y: 60), .buttons(0x08)]))
        #expect(f.contacts.count == 1 && f.buttons == [.left])
    }

    @Test mutating func countFieldLimitsMessages() throws {
        var p = Packet.touch([.finger(id: 2, down: true, x: 1, y: 1), .finger(id: 3, down: true, x: 2, y: 2)])
        p[1] = 1
        let f = try dec(p)
        #expect(f.contacts.map(\.id) == [2])
    }

    @Test mutating func resetForgetsFingers() throws {
        _ = d.decode(Packet.touch([.finger(id: 2, down: true, x: 1, y: 1)]))
        d.reset()
        let f = try dec(Packet.touch([.buttons(0)]))
        #expect(f.contacts.isEmpty)
    }
}
