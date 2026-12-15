import AppKit
import CTH470Core

/// Menu-bar icon and settings menu.
final class StatusMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let driver: Driver

    init(driver: Driver) {
        self.driver = driver
        super.init()
        item.button?.image = NSImage(systemSymbolName: "applepencil.tip", accessibilityDescription: "CTH-470 driver")
            ?? NSImage(systemSymbolName: "pencil", accessibilityDescription: "CTH-470 driver")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        refreshIcon()
    }

    func refreshIcon() {
        item.button?.appearsDisabled = driver.tablet.connectedModel == nil
    }

    // Rebuild every time the menu opens so it always shows the current state.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let cfg = driver.config

        let status = driver.tablet.connectedModel.map { "\($0.name) connected" } ?? "Tablet not connected"
        menu.addItem(disabled(status))
        if !Permissions.inputMonitoring || !Permissions.postEvents {
            var missing: [String] = []
            if !Permissions.inputMonitoring { missing.append("Input Monitoring") }
            if !Permissions.postEvents { missing.append("Accessibility") }
            menu.addItem(action("Allow \(missing.joined(separator: " & "))…", #selector(openPermissions)))
        }
        menu.addItem(.separator())

        let displays = NSMenuItem(title: "Map Pen To", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        let all = action("All Displays", #selector(pickDisplay(_:)))
        all.tag = -1
        all.state = cfg.displayIndex == nil ? .on : .off
        sub.addItem(all)
        for (i, id) in Displays.activeIDs().enumerated() {
            let d = action(Displays.name(id) + (i == 0 ? " (main)" : ""), #selector(pickDisplay(_:)))
            d.tag = i
            d.state = cfg.displayIndex == i ? .on : .off
            sub.addItem(d)
        }
        displays.submenu = sub
        menu.addItem(displays)
        menu.addItem(toggle("Keep Proportions", cfg.keepAspectRatio, #selector(toggleAspect)))
        menu.addItem(toggle("Left-Handed", cfg.leftHanded, #selector(toggleLeftHanded)))
        menu.addItem(.separator())
        menu.addItem(toggle("Touch", cfg.touchEnabled, #selector(toggleTouch)))
        menu.addItem(toggle("Tap to Click", cfg.tapToClick, #selector(toggleTap)))
        menu.addItem(toggle("Natural Scrolling", cfg.naturalScrolling, #selector(toggleNatural)))
        menu.addItem(.separator())
        menu.addItem(action("Edit Settings File…", #selector(editConfig)))
        menu.addItem(action("Reload Settings", #selector(reloadConfig)))
        menu.addItem(.separator())
        let quit = action("Quit CTH-470 Driver", #selector(quit))
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    private func action(_ title: String, _ sel: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        i.target = self
        return i
    }

    private func toggle(_ title: String, _ on: Bool, _ sel: Selector) -> NSMenuItem {
        let i = action(title, sel)
        i.state = on ? .on : .off
        return i
    }

    @objc private func pickDisplay(_ sender: NSMenuItem) {
        driver.updateConfig { $0.displayIndex = sender.tag < 0 ? nil : sender.tag }
    }
    @objc private func toggleAspect() { driver.updateConfig { $0.keepAspectRatio.toggle() } }
    @objc private func toggleLeftHanded() { driver.updateConfig { $0.leftHanded.toggle() } }
    @objc private func toggleTouch() { driver.updateConfig { $0.touchEnabled.toggle() } }
    @objc private func toggleTap() { driver.updateConfig { $0.tapToClick.toggle() } }
    @objc private func toggleNatural() { driver.updateConfig { $0.naturalScrolling.toggle() } }
    @objc private func reloadConfig() { driver.reloadConfig() }
    @objc private func openPermissions() { Permissions.request(); Permissions.openSettings() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func editConfig() {
        let url = DriverConfig.defaultURL
        if !FileManager.default.fileExists(atPath: url.path) { try? driver.config.save(to: url) }
        NSWorkspace.shared.open(url)
    }
}
