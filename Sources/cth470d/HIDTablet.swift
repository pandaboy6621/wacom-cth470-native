import CTH470Core
import Foundation
import IOKit.hid

/// Finds CTH-470/670 tablets over USB, switches the pen interface into Wacom
/// mode, and delivers raw reports (report ID at byte 0, like Linux's data[]).
final class HIDTablet {
    struct Interface {
        let device: IOHIDDevice
        let model: TabletModel
        let maxReportSize: Int
        let buffer: UnsafeMutablePointer<UInt8>
        let seized: Bool
        var isPen: Bool { maxReportSize < 32 }
    }

    var onReport: ((_ model: TabletModel, _ bytes: [UInt8]) -> Void)?
    var onConnectionChange: ((_ connected: TabletModel?) -> Void)?
    var log: (String) -> Void = { print($0) }

    private let manager: IOHIDManager
    private var interfaces: [IOHIDDevice: Interface] = [:]

    init() {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    var connectedModel: TabletModel? { interfaces.values.first?.model }

    func start() {
        let matches = TabletModel.all.map {
            [kIOHIDVendorIDKey: TabletModel.vendorID, kIOHIDProductIDKey: $0.productID] as CFDictionary
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, device in
            Unmanaged<HIDTablet>.fromOpaque(ctx!).takeUnretainedValue().attach(device)
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, device in
            Unmanaged<HIDTablet>.fromOpaque(ctx!).takeUnretainedValue().detach(device)
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let r = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        if r != kIOReturnSuccess {
            log("IOHIDManagerOpen failed: \(String(format: "0x%08x", r)). Is Input Monitoring allowed for cth470d?")
        }
    }

    private func attach(_ device: IOHIDDevice) {
        guard interfaces[device] == nil,
              let pid = prop(device, kIOHIDProductIDKey) as? Int,
              let model = TabletModel.forProductID(pid) else { return }
        let maxSize = max(prop(device, kIOHIDMaxInputReportSizeKey) as? Int ?? 64, 64)
        let usagePage = prop(device, kIOHIDPrimaryUsagePageKey) as? Int ?? -1
        let usage = prop(device, kIOHIDPrimaryUsageKey) as? Int ?? -1
        let reported = prop(device, kIOHIDMaxInputReportSizeKey) as? Int ?? -1

        // Seize so macOS stops also treating the tablet as a plain mouse.
        // Fall back to shared access if seizing isn't allowed.
        var seized = true
        if IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice)) != kIOReturnSuccess {
            seized = false
            IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: maxSize)
        let iface = Interface(device: device, model: model, maxReportSize: reported > 0 ? reported : maxSize,
                              buffer: buffer, seized: seized)
        interfaces[device] = iface

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(device, buffer, maxSize, { ctx, _, sender, _, reportID, report, length in
            let me = Unmanaged<HIDTablet>.fromOpaque(ctx!).takeUnretainedValue()
            let bytes = Array(UnsafeBufferPointer(start: report, count: length))
            me.deliver(sender: sender, reportID: reportID, bytes: bytes)
        }, ctx)

        log("Attached \(model.name) interface: usagePage=0x\(String(usagePage, radix: 16)) usage=0x\(String(usage, radix: 16)) maxInputReport=\(reported) seized=\(seized) role=\(iface.isPen ? "pen" : "touch")")
        if iface.isPen { switchToWacomMode(device) }
        onConnectionChange?(model)
    }

    private func detach(_ device: IOHIDDevice) {
        guard let iface = interfaces.removeValue(forKey: device) else { return }
        IOHIDDeviceRegisterInputReportCallback(device, iface.buffer, iface.maxReportSize, nil, nil)
        iface.buffer.deallocate()
        log("Detached \(iface.model.name) interface")
        onConnectionChange?(connectedModel)
    }

    private func deliver(sender: UnsafeMutableRawPointer?, reportID: UInt32, bytes: [UInt8]) {
        guard let sender else { return }
        let device = Unmanaged<IOHIDDevice>.fromOpaque(sender).takeUnretainedValue()
        guard let iface = interfaces[device] else { return }
        onReport?(iface.model, BambooProtocol.normalize(bytes, reportID: reportID))
    }

    /// Linux wacom_set_device_mode(): set feature report 2 to [2, 2] and read it
    /// back until byte 1 confirms the mode, a few tries at most.
    private func switchToWacomMode(_ device: IOHIDDevice) {
        let report = BambooProtocol.modeSwitchFeature
        for attempt in 1...5 {
            let setResult = report.withUnsafeBufferPointer {
                IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, CFIndex(report[0]), $0.baseAddress!, $0.count)
            }
            var readBack = [UInt8](repeating: 0, count: 2)
            var len = CFIndex(readBack.count)
            let getResult = readBack.withUnsafeMutableBufferPointer {
                IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, CFIndex(report[0]), $0.baseAddress!, &len)
            }
            if setResult == kIOReturnSuccess && getResult == kIOReturnSuccess && len >= 2 && readBack[1] == report[1] {
                log("Pen interface switched to Wacom mode (attempt \(attempt))")
                return
            }
            log(String(format: "Mode switch attempt %d: set=0x%08x get=0x%08x readBack=%@", attempt, setResult, getResult,
                       readBack.map { String(format: "%02x", $0) }.joined(separator: " ")))
        }
        log("Could not confirm Wacom mode; pen may still behave like a plain mouse.")
    }

    private func prop(_ device: IOHIDDevice, _ key: String) -> Any? {
        IOHIDDeviceGetProperty(device, key as CFString)
    }
}
