import AppKit

final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let zoneEngine = ZoneEngine()
    private let accessibility = AccessibilityWindowController()
    private lazy var overlay = OverlayController(zoneEngine: zoneEngine)
    private lazy var hotkeys = HotkeyController()
    private lazy var gestures = GestureController(
        zoneEngine: zoneEngine,
        accessibility: accessibility,
        overlay: overlay,
        notifier: notifier
    )
    private let notifier = NotificationController()
    private var permissionTimer: Timer?
    private var lastHadProblem = false
    private var lastActiveDisplay = ""

    // The active display is the one under the pointer; column hotkeys, the menu
    // and the menu bar icon all apply to it.
    private var activeScreen: NSScreen? {
        CoordinateSpace.screen(containing: NSEvent.mouseLocation)
    }

    private var activeLayout: DisplayLayout {
        activeScreen.map { zoneEngine.layout(for: $0) } ?? DisplayLayout(columns: 3, rows: 1)
    }

    private var hasProblem: Bool {
        !accessibility.isTrusted || !gestures.isRunning
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        gestures.onLayoutChanged = { [weak self] in
            self?.refreshStatus()
        }

        configureStatusItem()
        registerHotkeys()
        _ = accessibility.requestTrust(prompt: true)
        gestures.start()
        refreshStatus()
        startPermissionTimer()
    }

    private func startPermissionTimer() {
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            self?.checkPermissions()
        }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
    }

    private func checkPermissions() {
        if accessibility.isTrusted && !gestures.isRunning {
            gestures.start()
        }
        let activeDisplay = activeScreen.map(ZoneEngine.key(for:)) ?? ""
        if hasProblem != lastHadProblem || activeDisplay != lastActiveDisplay {
            refreshStatus()
        }
    }

    private func refreshStatus() {
        lastHadProblem = hasProblem
        lastActiveDisplay = activeScreen.map(ZoneEngine.key(for:)) ?? ""
        updateStatusIcon()
        rebuildMenu()
    }

    // Rebuild on open so the menu reflects the display the pointer is on now.
    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshStatus()
    }

    private func configureStatusItem() {
        updateStatusIcon()
        rebuildMenu()
    }

    private func updateStatusIcon() {
        statusItem.button?.title = ""
        let layout = activeLayout
        let bottom = hasProblem ? "!" : "\(layout.rows):\(layout.columns)"
        statusItem.button?.image = Self.stackedIcon(top: "UW", bottom: bottom)
        statusItem.button?.imagePosition = .imageOnly
    }

    private static func stackedIcon(top: String, bottom: String) -> NSImage {
        let height = NSStatusBar.system.thickness
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: floor(height * 0.4), weight: .bold)
        ]
        let topLine = NSAttributedString(string: top, attributes: attributes)
        let bottomLine = NSAttributedString(string: bottom, attributes: attributes)
        let width = ceil(max(topLine.size().width, bottomLine.size().width))
        let lineHeight = ceil(max(topLine.size().height, bottomLine.size().height))
        let gap = max(0, floor((height - 2 * lineHeight) / 2))

        let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { _ in
            topLine.draw(at: NSPoint(x: (width - topLine.size().width) / 2, y: gap))
            bottomLine.draw(at: NSPoint(x: (width - bottomLine.size().width) / 2, y: gap + lineHeight))
            return true
        }
        image.isTemplate = true
        return image
    }

    private func rebuildMenu() {
        // Reuse one menu so menuNeedsUpdate can refill it while it opens.
        let menu = statusItem.menu ?? NSMenu()
        menu.removeAllItems()
        menu.delegate = self

        if hasProblem {
            addPermissionWarning(to: menu)
        }

        // Both submenus apply to the display under the pointer only.
        let layout = activeLayout
        menu.addItem(NSMenuItem(title: activeScreen?.localizedName ?? "Display", action: nil, keyEquivalent: ""))
        menu.addItem(countSubmenu(
            title: "Columns",
            word: "Column",
            range: ZoneEngine.validCounts,
            current: layout.columns,
            action: #selector(selectMode(_:))
        ))
        menu.addItem(countSubmenu(
            title: "Rows",
            word: "Row",
            range: 1...ZoneEngine.maxRows,
            current: layout.rows,
            action: #selector(selectRows(_:))
        ))

        menu.addItem(.separator())

        let permissionItem = NSMenuItem(
            title: "Request Accessibility Permission",
            action: #selector(requestAccessibilityPermission),
            keyEquivalent: ""
        )
        permissionItem.target = self
        menu.addItem(permissionItem)

        let retapItem = NSMenuItem(
            title: "Restart Drag Watcher",
            action: #selector(restartDragWatcher),
            keyEquivalent: ""
        )
        retapItem.target = self
        menu.addItem(retapItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit Ultra-W Tiling",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func countSubmenu(
        title: String,
        word: String,
        range: ClosedRange<Int>,
        current: Int,
        action: Selector
    ) -> NSMenuItem {
        let submenu = NSMenu(title: title)
        for count in range {
            let item = NSMenuItem(
                title: count == 1 ? "1 \(word)" : "\(count) \(word)s",
                action: action,
                keyEquivalent: ""
            )
            item.target = self
            item.tag = count
            item.state = count == current ? .on : .off
            submenu.addItem(item)
        }

        let parent = NSMenuItem(title: "\(title): \(current)", action: nil, keyEquivalent: "")
        parent.submenu = submenu
        return parent
    }

    private func addPermissionWarning(to menu: NSMenu) {
        let trusted = accessibility.isTrusted
        let message = trusted
            ? "Drag watcher not running — check Input Monitoring"
            : "Accessibility permission missing"
        menu.addItem(NSMenuItem(title: message, action: nil, keyEquivalent: ""))

        let openItem = NSMenuItem(
            title: "Open Privacy Settings…",
            action: #selector(openPrivacySettings),
            keyEquivalent: ""
        )
        openItem.target = self
        menu.addItem(openItem)

        if !trusted {
            menu.addItem(NSMenuItem(
                title: "After granting, remove and re-add the app if it still fails",
                action: nil,
                keyEquivalent: ""
            ))
        }

        menu.addItem(.separator())
    }

    @objc private func openPrivacySettings() {
        let pane = accessibility.isTrusted ? "Privacy_ListenEvent" : "Privacy_Accessibility"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    private func registerHotkeys() {
        for count in ZoneEngine.validCounts {
            hotkeys.registerModeHotkey(count: count) { [weak self] in
                self?.setMode(count)
            }
        }
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        setMode(sender.tag)
    }

    @objc private func selectRows(_ sender: NSMenuItem) {
        guard let screen = activeScreen else {
            return
        }

        var layout = zoneEngine.layout(for: screen)
        layout.rows = sender.tag
        zoneEngine.setLayout(layout, for: screen)
        refreshStatus()
        let applied = zoneEngine.layout(for: screen)
        notifier.showLayoutChanged(display: screen.localizedName, columns: applied.columns, rows: applied.rows)
    }

    private func setMode(_ count: Int) {
        guard ZoneEngine.validCounts.contains(count) else {
            return
        }

        guard let screen = activeScreen else {
            return
        }

        var layout = zoneEngine.layout(for: screen)
        layout.columns = count
        zoneEngine.setLayout(layout, for: screen)
        refreshStatus()
        let applied = zoneEngine.layout(for: screen)
        notifier.showLayoutChanged(display: screen.localizedName, columns: applied.columns, rows: applied.rows)
    }

    @objc private func requestAccessibilityPermission() {
        _ = accessibility.requestTrust(prompt: true)
        refreshStatus()
    }

    @objc private func restartDragWatcher() {
        gestures.stop()
        gestures.start()
        refreshStatus()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
