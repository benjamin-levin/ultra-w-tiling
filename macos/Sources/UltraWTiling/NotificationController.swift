import AppKit
import UserNotifications

final class NotificationController: NSObject, UNUserNotificationCenterDelegate {
    // Every message reuses one identifier, so a new one replaces the last
    // instead of stacking while A/Z/C/X are tapped.
    private static let identifier = "org.powerhouse.UltraWTiling.layout"
    private let center = UNUserNotificationCenter.current()
    private var authorized = false
    private let banner = BannerController()

    override init() {
        super.init()
        center.delegate = self
        center.requestAuthorization(options: [.alert]) { [weak self] granted, error in
            DispatchQueue.main.async {
                self?.authorized = granted
            }
            if !granted {
                debugLog("Notifications not allowed, using on-screen banner: \(error?.localizedDescription ?? "denied")")
            }
        }
    }

    func showLayoutChanged(display: String, columns: Int, rows: Int) {
        showMessage("\(display): \(Self.plural(columns, "column")) × \(Self.plural(rows, "row"))")
    }

    // macOS can refuse notifications for a locally signed app without ever
    // prompting, so fall back to an on-screen banner on the active display.
    func showMessage(_ message: String) {
        guard authorized else {
            banner.show(message)
            return
        }

        let content = UNMutableNotificationContent()
        content.title = "Ultra-W Tiling"
        content.body = message
        let request = UNNotificationRequest(identifier: Self.identifier, content: content, trigger: nil)
        center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
        center.add(request)
    }

    // Show banners even while the app counts as frontmost (e.g. its menu is open).
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner])
    }

    private static func plural(_ count: Int, _ word: String) -> String {
        count == 1 ? "1 \(word)" : "\(count) \(word)s"
    }
}

// A short-lived HUD at the top of the display under the pointer.
private final class BannerController {
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    func show(_ message: String) {
        let screen = CoordinateSpace.screen(containing: NSEvent.mouseLocation) ?? NSScreen.main
        guard let screen else {
            return
        }

        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 15, weight: .semibold)
        label.textColor = .white
        label.sizeToFit()

        let size = NSSize(width: label.frame.width + 32, height: label.frame.height + 18)
        let frame = NSRect(
            x: screen.visibleFrame.midX - size.width / 2,
            y: screen.visibleFrame.maxY - size.height - 24,
            width: size.width,
            height: size.height
        )

        let panel = self.panel ?? makePanel()
        panel.setFrame(frame, display: false)
        let background = NSView(frame: NSRect(origin: .zero, size: size))
        background.wantsLayer = true
        background.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.78).cgColor
        background.layer?.cornerRadius = 10
        label.frame.origin = NSPoint(x: 16, y: 9)
        background.addSubview(label)
        panel.contentView = background
        panel.orderFrontRegardless()
        self.panel = panel

        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.panel?.orderOut(nil)
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        // Above the drag overlay, which sits at .statusBar.
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        return panel
    }
}
