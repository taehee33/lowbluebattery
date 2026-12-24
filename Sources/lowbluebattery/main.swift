import AppKit
import BatteryCore
import Combine
import SwiftUI
import UserNotifications

/// 클릭을 상태 막대 버튼으로 넘기기 위해 마우스 이벤트를 받지 않는다.
private final class PassthroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private struct BarRoot: View {
    @ObservedObject var model: BatteryModel
    var body: some View { BarLabel(snapshot: model.snapshot, style: model.barStyle) }
}

private struct PanelRoot: View {
    @ObservedObject var model: BatteryModel
    let openSettings: () -> Void
    var body: some View {
        PanelView(snapshot: model.snapshot, notice: model.notice, isRefreshing: model.isRefreshing,
                  refresh: { Task { await model.refresh() } },
                  openSettings: openSettings, quit: { NSApp.terminate(nil) })
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, UNUserNotificationCenterDelegate {
    private let model = BatteryModel()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var settingsWindow: NSWindow?
    private var label: NSView?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        setUpStatusItem()
        let panel = NSHostingController(rootView: PanelRoot(model: model) { [weak self] in self?.showSettings() })
        panel.sizingOptions = .preferredContentSize
        popover.contentViewController = panel
        popover.behavior = .transient
        model.start()
    }

    private func setUpStatusItem() {
        guard let button = statusItem.button else { return }
        let view = PassthroughHostingView(rootView: BarRoot(model: model))
        button.addSubview(view)
        label = view
        button.target = self
        button.action = #selector(togglePopover)
        // 값이 바뀐 뒤의 크기를 재야 하므로 다음 실행 루프에서 배치한다.
        model.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.layoutStatusItem() }
            .store(in: &cancellables)
        layoutStatusItem()
    }

    private func layoutStatusItem() {
        guard let button = statusItem.button, let label else { return }
        let width = label.fittingSize.width
        if statusItem.length != width { statusItem.length = width }
        label.frame = NSRect(x: 0, y: 0, width: width, height: button.bounds.height)
        let summary = BarLabel.summary(model.snapshot)
        button.toolTip = summary
        button.setAccessibilityLabel(summary)
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            Task { await model.refresh() }
        }
    }

    private func showSettings() {
        popover.performClose(nil)
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            window.title = "lowbluebattery 설정"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // 입력하던 숫자를 확정한다.
        settingsWindow?.makeFirstResponder(nil)
        TintPanel.shared.close()
    }

    /// 이미 실행 중인 앱을 다시 열면 설정을 보여준다.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
