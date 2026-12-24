import SwiftUI

/// 기기 아이콘의 색. 기본 색 이름이나 직접 고른 색의 "#RRGGBB"를 저장한다.
/// 빨간색은 배터리 부족 표시와 헷갈려서 기본 색에서 뺐다.
public struct DeviceTint: RawRepresentable, Codable, Hashable, Identifiable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public var id: String { rawValue }

    public static let blue = DeviceTint(rawValue: "blue")
    public static let teal = DeviceTint(rawValue: "teal")
    public static let green = DeviceTint(rawValue: "green")
    public static let yellow = DeviceTint(rawValue: "yellow")
    public static let purple = DeviceTint(rawValue: "purple")
    public static let brown = DeviceTint(rawValue: "brown")
    public static let presets = [blue, teal, green, yellow, purple, brown]

    public init?(_ color: NSColor) {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        let parts = [c.redComponent, c.greenComponent, c.blueComponent].map { Int((min(1, max(0, $0)) * 255).rounded()) }
        rawValue = String(format: "#%02X%02X%02X", parts[0], parts[1], parts[2])
    }

    public var isCustom: Bool { !Self.presets.contains(self) }

    public var nsColor: NSColor {
        switch self {
        case .blue: return .systemBlue
        case .teal: return .systemTeal
        case .green: return .systemGreen
        case .yellow: return .systemYellow
        case .purple: return .systemPurple
        case .brown: return .systemBrown
        default:
            guard rawValue.count == 7, rawValue.hasPrefix("#"), let v = UInt32(rawValue.dropFirst(), radix: 16) else { return .labelColor }
            return NSColor(srgbRed: Double(v >> 16 & 0xFF) / 255, green: Double(v >> 8 & 0xFF) / 255,
                           blue: Double(v & 0xFF) / 255, alpha: 1)
        }
    }

    public var color: Color { Color(nsColor: nsColor) }

    public var title: String {
        switch self {
        case .blue: "파랑"
        case .teal: "청록"
        case .green: "초록"
        case .yellow: "노랑"
        case .purple: "보라"
        case .brown: "갈색"
        default: rawValue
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

/// 지금 저장된 모양과 색에 적용할 변경. 색상 창이 열린 채 모양을 바꿔도 서로 덮어쓰지 않는다.
public typealias AppearanceEdit = (inout DeviceAppearance) -> Void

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
    let change: (AppearanceEdit) -> Void

    public init(device: Device, change: @escaping (AppearanceEdit) -> Void) {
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
                    Button { change { $0.symbol = choice.symbol } } label: {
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
            HStack(spacing: 6) {
                swatch(nil)
                ForEach(DeviceTint.presets) { swatch($0) }
                customSwatch
            }
            Button("기본값으로 되돌리기") { change { $0 = DeviceAppearance() } }
                .controlSize(.small).padding(.top, 6)
        }
        .padding(14)
        .onAppear { TintPanel.shared.close(unlessFor: device.id) }
    }

    /// 무지개 테두리 안에 직접 고른 색을 보여준다. 누르면 색상 창이 열린다.
    private var customSwatch: some View {
        let custom = current.tint.flatMap { $0.isCustom ? $0 : nil }
        let rainbow = AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center)
        return Button {
            TintPanel.shared.open(for: device) { tint in change { $0.tint = tint } }
        } label: {
            ZStack {
                Circle().fill(rainbow)
                if let custom {
                    Circle().fill(custom.color).padding(3)
                } else {
                    Image(systemName: "plus").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                }
            }
            .frame(width: 18, height: 18)
            .padding(3)
            .overlay(Circle().strokeBorder(.primary.opacity(custom == nil ? 0 : 0.7), lineWidth: 1.5))
            .contentShape(Circle())
        }
        .buttonStyle(.plain).help("직접 고르기").accessibilityLabel("색 직접 고르기")
        .accessibilityAddTraits(custom == nil ? [] : .isSelected)
    }

    private func swatch(_ tint: DeviceTint?) -> some View {
        let selected = current.tint == tint
        let title = tint?.title ?? "기본색"
        return Button { change { $0.tint = tint } } label: {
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

/// 설정의 기기 항목. 아이콘을 바꾸거나 기기를 숨기고, 값을 주는 기기는 남은 시간도 켜고 끈다.
public struct DeviceSettingRow: View {
    let device: Device
    @Binding var isShown: Bool
    @Binding var showsHoursLeft: Bool
    let change: (AppearanceEdit) -> Void
    @State private var isPicking = false

    public init(device: Device, isShown: Binding<Bool>, showsHoursLeft: Binding<Bool>,
                change: @escaping (AppearanceEdit) -> Void) {
        self.device = device
        self._isShown = isShown
        self._showsHoursLeft = showsHoursLeft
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
            if let note = device.sourceNote { Text(note).font(.caption) }
        }
        if device.hoursLeft != nil {
            Toggle(isOn: $showsHoursLeft) {
                Text("남은 시간 표시")
                Text("G HUB가 지금 소비 전력으로 계산한 값").font(.caption)
            }
            .toggleStyle(.switch).controlSize(.small)
            .padding(.leading, 16)
            .disabled(!isShown)
            .accessibilityLabel("\(device.name) 남은 시간 표시")
        }
    }
}
