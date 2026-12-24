import SwiftUI

/// 잔량 단계. 초록, 노랑, 빨강으로 구분해 표시한다.
public enum BatteryLevel: Equatable, Sendable {
    case low, medium, high

    /// 막대처럼 넓은 면에 쓰는 색.
    var fill: Color {
        switch self {
        case .low: .red
        case .medium: .yellow
        case .high: .green
        }
    }

    /// 글자에 쓰는 색. 밝은 배경에서는 노랑과 초록이 잘 안 읽혀서 더 어두운 색을 쓴다.
    var text: Color {
        switch self {
        case .low: .red
        case .medium: Self.readable(light: NSColor(srgbRed: 0.60, green: 0.40, blue: 0, alpha: 1), dark: .systemYellow)
        case .high: Self.readable(light: NSColor(srgbRed: 0.08, green: 0.48, blue: 0.20, alpha: 1), dark: .systemGreen)
        }
    }

    private static func readable(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
    }
}

extension Snapshot {
    /// 노란색 기준이 빨간색 기준보다 최소한 이만큼 높아야 한다.
    public static let levelGap = 5

    /// 단계 표시가 꺼져 있으면 충전이 필요한 기기만 빨간색으로 표시한다.
    public func level(of device: Device) -> BatteryLevel? {
        guard let mediumThreshold else { return device.isLow(threshold: lowThreshold) ? .low : nil }
        if device.percent <= lowThreshold { return .low }
        return device.percent <= mediumThreshold ? .medium : .high
    }
}
