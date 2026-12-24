import SwiftUI

/// 빨간색은 배터리 부족 표시로만 쓰므로 고를 수 있는 색에서 뺐다.
public enum DeviceTint: String, Codable, CaseIterable, Identifiable, Sendable {
    case blue, teal, green, yellow, purple, brown
    public var id: String { rawValue }
    public var color: Color {
        switch self {
        case .blue: .blue
        case .teal: .teal
        case .green: .green
        case .yellow: .yellow
        case .purple: .purple
        case .brown: .brown
        }
    }
    public var title: String {
        switch self {
        case .blue: "파랑"
        case .teal: "청록"
        case .green: "초록"
        case .yellow: "노랑"
        case .purple: "보라"
        case .brown: "갈색"
        }
    }
}

public enum DeviceSymbol {
    public static let choices: [(symbol: String, title: String)] = [
        ("computermouse", "마우스"), ("computermouse.fill", "채운 마우스"),
        ("magicmouse", "매직 마우스"), ("magicmouse.fill", "채운 매직 마우스"),
        ("keyboard", "키보드"), ("keyboard.fill", "채운 키보드"),
        ("rectangle.and.hand.point.up.left", "트랙패드"), ("headphones", "헤드폰"),
        ("gamecontroller.fill", "게임"), ("briefcase.fill", "업무"),
        ("house.fill", "집"), ("star.fill", "별"),
    ]
}

/// 사용자가 기기별로 고른 모양과 색. nil이면 기본값을 쓴다.
public struct DeviceAppearance: Codable, Equatable, Sendable {
    public var symbol: String?
    public var tint: DeviceTint?
    public init(symbol: String? = nil, tint: DeviceTint? = nil) {
        self.symbol = symbol
        self.tint = tint
    }
}

struct DeviceIcon: View {
    let device: Device
    var low = false
    var body: some View {
        Image(systemName: device.symbol)
            .foregroundStyle(device.appearance?.tint?.color ?? (low ? .red : .primary))
    }
}

/// 설정에서 모양과 색을 고르는 화면.
public struct AppearancePicker: View {
    let device: Device
    let change: (DeviceAppearance) -> Void

    public init(device: Device, change: @escaping (DeviceAppearance) -> Void) {
        self.device = device
        self.change = change
    }

    private var current: DeviceAppearance { device.appearance ?? DeviceAppearance() }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("모양").font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 6), count: 6), spacing: 6) {
                ForEach(DeviceSymbol.choices, id: \.symbol) { choice in
                    let selected = device.symbol == choice.symbol
                    Button { change(DeviceAppearance(symbol: choice.symbol, tint: current.tint)) } label: {
                        Image(systemName: choice.symbol)
                            .font(.system(size: 15))
                            .foregroundStyle(current.tint?.color ?? .primary)
                            .frame(width: 34, height: 30)
                            .background(.primary.opacity(selected ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(choice.title).accessibilityLabel(choice.title)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Text("색").font(.caption).foregroundStyle(.secondary).padding(.top, 4)
            HStack(spacing: 10) {
                swatch(nil)
                ForEach(DeviceTint.allCases) { swatch($0) }
            }
            .padding(.leading, 4)
            Button("기본값으로 되돌리기") { change(DeviceAppearance()) }
                .controlSize(.small).padding(.top, 6)
        }
        .padding(14)
    }

    private func swatch(_ tint: DeviceTint?) -> some View {
        let selected = current.tint == tint
        let title = tint?.title ?? "기본색"
        return Button { change(DeviceAppearance(symbol: current.symbol, tint: tint)) } label: {
            Circle().fill(tint?.color ?? .primary)
                .frame(width: 18, height: 18)
                .padding(3)
                .overlay(Circle().strokeBorder(.primary.opacity(selected ? 0.7 : 0), lineWidth: 1.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain).help(title).accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 설정 목록의 한 줄. 아이콘을 바꾸거나 기기를 숨긴다.
public struct DeviceSettingRow: View {
    let device: Device
    @Binding var isShown: Bool
    let change: (DeviceAppearance) -> Void
    @State private var isPicking = false

    public init(device: Device, isShown: Binding<Bool>, change: @escaping (DeviceAppearance) -> Void) {
        self.device = device
        self._isShown = isShown
        self.change = change
    }

    public var body: some View {
        LabeledContent {
            HStack(spacing: 14) {
                Button { isPicking = true } label: { DeviceIcon(device: device).frame(width: 28) }
                    .help("아이콘 변경").accessibilityLabel("\(device.name) 아이콘 변경")
                    .popover(isPresented: $isPicking, arrowEdge: .trailing) {
                        AppearancePicker(device: device, change: change)
                    }
                Toggle("\(device.name) 표시", isOn: $isShown).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
        } label: {
            Text(device.name).lineLimit(1).foregroundStyle(isShown ? .primary : .secondary)
        }
    }
}
