import MacCoolCore
import SwiftUI

@main
@MainActor
enum MacCoolApp {
    private static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.mainMenu = mainMenu()
        app.run()
    }

    private static func mainMenu() -> NSMenu {
        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let item = NSMenuItem()
            item.submenu = NSMenu(title: title)
            items.forEach { item.submenu?.addItem($0) }
            return item
        }
        let menu = NSMenu()
        menu.addItem(submenu("맥쿨", [
            NSMenuItem(title: "맥쿨에 관하여", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""),
            .separator(),
            NSMenuItem(title: "맥쿨 가리기", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"),
            NSMenuItem(title: "맥쿨 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"),
        ]))
        menu.addItem(submenu("윈도우", [
            NSMenuItem(title: "닫기", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"),
            NSMenuItem(title: "최소화", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"),
        ]))
        return menu
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = AppModel()
    let updates = UpdateChecker(current: AppInfo.version, fetch: UpdateChecker.latestRelease(of: AppInfo.repository))
    private var statusItem: StatusItemController?
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = StatusItemController(model: model, updates: updates) { [weak self] in self?.showMainWindow() }
        updates.start()
        // Stay in the menu bar when macOS starts the app at login.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !atLogin { showMainWindow() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showMainWindow()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.prepareToQuit { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    func showMainWindow() {
        if window == nil {
            let content = MainView().environmentObject(model).environmentObject(updates)
            let new = NSWindow(contentViewController: NSHostingController(rootView: content))
            new.title = "맥쿨"
            new.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            new.setContentSize(NSSize(width: 860, height: 640))
            new.contentMinSize = NSSize(width: 760, height: 520)
            new.isReleasedWhenClosed = false
            new.delegate = self
            new.center()
            new.setFrameAutosaveName("main")
            window = new
        }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Without a window the app lives in the menu bar only, and nothing needs redrawing.
    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil
        window = nil
        NSApp.setActivationPolicy(.accessory)
    }
}
