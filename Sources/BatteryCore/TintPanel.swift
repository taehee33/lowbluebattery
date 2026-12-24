import AppKit

/// 기기 색을 고르는 macOS 색상 창. 색상 창을 누르면 설정의 팝오버가 닫히므로 화면과 따로 관리한다.
@MainActor
public final class TintPanel: NSObject {
    public static let shared = TintPanel()

    private var deviceID: String?
    private var pick: ((DeviceTint) -> Void)?

    func open(for device: Device, pick: @escaping (DeviceTint) -> Void) {
        let panel = NSColorPanel.shared
        detach()
        panel.showsAlpha = false
        panel.isContinuous = true
        if let color = device.appearance?.tint?.nsColor { panel.color = color }
        panel.title = "\(device.name) 색"
        deviceID = device.id
        self.pick = pick
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged))
        panel.makeKeyAndOrderFront(nil)
    }

    /// 다른 기기의 설정을 열었을 때 이전 기기의 색이 바뀌지 않게 닫는다.
    func close(unlessFor id: String) {
        if deviceID != id { close() }
    }

    public func close() {
        guard deviceID != nil else { return }
        detach()
        NSColorPanel.shared.close()
    }

    private func detach() {
        NSObject.cancelPreviousPerformRequests(withTarget: self)
        NSColorPanel.shared.setTarget(nil)
        NSColorPanel.shared.setAction(nil)
        deviceID = nil
        pick = nil
    }

    /// 끌어서 고르는 동안 저장과 위젯 갱신이 몰리지 않도록 멈춘 뒤에 반영한다.
    @objc private func colorChanged() {
        NSObject.cancelPreviousPerformRequests(withTarget: self)
        perform(#selector(apply), with: nil, afterDelay: 0.15)
    }

    @objc private func apply() {
        guard let tint = DeviceTint(NSColorPanel.shared.color) else { return }
        pick?(tint)
    }
}
