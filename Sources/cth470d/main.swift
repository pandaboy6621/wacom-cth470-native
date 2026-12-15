import AppKit
import CTH470Core
import os

// cth470d — native Apple Silicon driver for the Wacom Bamboo CTH-470 (and CTH-670).
//
//   cth470d           run as a menu-bar app (normal use)
//   cth470d --dump    print raw and decoded reports to the terminal; posts no events
//   cth470d --verbose menu-bar app, also logging to stdout

let args = Set(CommandLine.arguments.dropFirst())
if args.contains("--help") || args.contains("-h") {
    print("""
    usage: cth470d [--dump] [--verbose] [--check]
      --dump     print raw + decoded tablet reports, post no events (for checking the protocol)
      --verbose  log to stdout as well as the system log
      --check    print displays, pen mapping and permission status, then exit
    Settings: \(DriverConfig.defaultURL.path)
    """)
    exit(0)
}

if args.contains("--check") {
    // Startup self-check: no HID access, no permission prompts, no events.
    let cfg = (try? DriverConfig.load()) ?? DriverConfig()
    print("Config: \(DriverConfig.defaultURL.path) (\(FileManager.default.fileExists(atPath: DriverConfig.defaultURL.path) ? "found" : "defaults"))")
    for (i, id) in Displays.activeIDs().enumerated() {
        print("Display \(i): \(Displays.name(id)) \(CGDisplayBounds(id))")
    }
    let target = Displays.target(index: cfg.displayIndex)
    let m = AreaMapper(model: .cth470, screen: target, keepAspectRatio: cfg.keepAspectRatio, leftHanded: cfg.leftHanded)
    print("Pen maps to \(target); tablet corners → \(m.map(x: 0, y: 0)) … \(m.map(x: 14720, y: 9200))")
    print("Input Monitoring allowed: \(Permissions.inputMonitoring); Accessibility (post events) allowed: \(Permissions.postEvents)")
    exit(0)
}

let dump = args.contains("--dump")
let verbose = args.contains("--verbose") || dump
let logger = Logger(subsystem: "local.cth470d", category: "driver")
let log: (String) -> Void = { msg in
    logger.log("\(msg, privacy: .public)")
    if verbose { print(msg); fflush(stdout) }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let driver: Driver
    var menu: StatusMenu?

    init(driver: Driver) { self.driver = driver }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Permissions.request(postEvents: !dump)
        if !dump {
            menu = StatusMenu(driver: driver)
            driver.onStatusChange = { [weak self] in self?.menu?.refreshIcon() }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.driver.rebuildMapper() }
        driver.start()
        log(dump ? "cth470d dump mode: plug in or touch the tablet. Ctrl-C to stop." : "cth470d running")
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate(driver: Driver(dumpMode: dump, log: log))
app.delegate = delegate
app.run()
