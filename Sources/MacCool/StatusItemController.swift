import AppKit
import Combine
import MacCoolCore
import SwiftUI

/// The menu bar item, and the widget it opens and closes.
@MainActor
final class StatusItemController: NSObject {
    private let model: AppModel
    private let updates: UpdateChecker
    private let openApp: () -> Void
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var panel: WidgetPanel?
    private var mouseMonitors: [Any] = []
    private var subscriptions: Set<AnyCancellable> = []
    private var segments: [MenuBarSegment] = []
    private var hasUpdate = false

    init(model: AppModel, updates: UpdateChecker, openApp: @escaping () -> Void) {
        self.model = model
        self.updates = updates
        self.openApp = openApp
        super.init()

        item.button?.target = self
        item.button?.action = #selector(toggleWidget)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        item.button?.imagePosition = .imageLeading
        updateItem()

        let settingsChange = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).map { _ in }
        // Delivered on the next turn of the main queue, when the new values are in place.
        model.objectWillChange.merge(with: updates.objectWillChange, settingsChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.updateItem() }
            .store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { [weak self] notification in
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if app != .current { self?.closeWidget() }
            }
            .store(in: &subscriptions)
    }

    private func updateItem() {
        guard let button = item.button else { return }
        let selection = UserDefaults.standard.string(forKey: "menuBarItems").flatMap(MenuBarSelection.init) ?? .standard
        let segments = selection.segments(model.snapshot)
        let symbol = selection.showsIcon(model.snapshot) ? (model.isOn ? "fan.fill" : "fan") : nil
        let hasUpdate = updates.announced != nil
        if self.segments != segments || self.hasUpdate != hasUpdate {
            self.segments = segments
            self.hasUpdate = hasUpdate
            button.attributedTitle = MenuBarTitle.make(segments, hasUpdate: hasUpdate)
        }
        if button.image?.accessibilityDescription != symbol {
            button.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: $0) }
        }
        let parts = ["맥쿨", hasUpdate ? "새 버전 있음" : "", selection.text(model.snapshot)]
        button.setAccessibilityLabel(parts.filter { !$0.isEmpty }.joined(separator: ", "))
    }

    @objc private func toggleWidget() {
        if panel == nil { openWidget() } else { closeWidget() }
    }

    private func openWidget() {
        guard let button = item.button, let window = button.window, let screen = window.screen ?? .main else { return }
        let content = WidgetView(openApp: { [weak self] in
            self?.closeWidget()
            self?.openApp()
        }).environmentObject(model).environmentObject(updates)
        let new = WidgetPanel(content: content, anchor: window.convertToScreen(button.convert(button.bounds, to: nil)), screen: screen)
        new.onCancel = { [weak self] in self?.closeWidget() }
        panel = new
        new.makeKeyAndOrderFront(nil)
        // The button clears its highlight when this click ends, so set it afterwards.
        DispatchQueue.main.async { [weak self] in self?.item.button?.highlight(self?.panel != nil) }

        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let outside = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in self?.closeUnlessOnItem() }
        let inside = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
            if let self, let window = event.window, window != panel, !(window is NSPanel) { closeUnlessOnItem() }
            return event
        }
        mouseMonitors = [outside, inside].compactMap { $0 }
    }

    /// A click on the item itself closes the widget through `toggleWidget`; closing it here too
    /// would make that click open it again.
    private func closeUnlessOnItem() {
        if let window = item.button?.window, window.frame.contains(NSEvent.mouseLocation) { return }
        closeWidget()
    }

    private func closeWidget() {
        guard let panel else { return }
        self.panel = nil
        mouseMonitors.forEach(NSEvent.removeMonitor)
        mouseMonitors = []
        panel.orderOut(nil)
        item.button?.highlight(false)
    }
}
