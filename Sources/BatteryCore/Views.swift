import SwiftUI

public enum BarStyle: String, CaseIterable, Identifiable, Sendable {
    case lowest, all, icon
    public static let standard = BarStyle.all
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .lowest: "가장 낮은 기기만"
        case .all: "모든 기기"
        case .icon: "아이콘만"
        }
    }
}

struct Meter: View {
    let device: Device
    let level: BatteryLevel?
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.12))
                Capsule().fill(level?.fill ?? .primary.opacity(0.55))
                    .frame(width: max(5, g.size.width * Double(device.percent) / 100))
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

struct PercentText: View {
    let device: Device
    let level: BatteryLevel?
    var body: some View {
        HStack(spacing: 2) {
            if device.isCharging { Image(systemName: "bolt.fill").imageScale(.small).accessibilityLabel("충전 중") }
            Text("\(device.percent)%").monospacedDigit()
        }
        .foregroundStyle(level?.text ?? .primary)
    }
}

/// 메뉴바에 표시되는 내용.
public struct BarLabel: View {
    let snapshot: Snapshot
    let style: BarStyle

    public init(snapshot: Snapshot, style: BarStyle) {
        self.snapshot = snapshot
        self.style = style
    }

    private var connected: [Device] { snapshot.devices.filter(\.isConnected) }
    private func low(_ d: Device) -> Bool { d.isLow(threshold: snapshot.lowThreshold) }

    public var body: some View {
        HStack(spacing: 8) {
            if let lowest = connected.first {
                switch style {
                case .lowest: item(lowest, suffix: "%")
                case .all: ForEach(connected) { item($0, suffix: "") }
                case .icon:
                    Image(systemName: Self.batterySymbol(lowest.percent))
                        .foregroundStyle(snapshot.level(of: lowest)?.text ?? .primary)
                }
            } else {
                Image(systemName: "battery.0percent").foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 6)
        .fixedSize()
    }

    private func item(_ d: Device, suffix: String) -> some View {
        HStack(spacing: 3) {
            DeviceIcon(device: d, low: low(d))
            if d.isCharging { Image(systemName: "bolt.fill").font(.system(size: 9)) }
            Text("\(d.percent)\(suffix)").monospacedDigit()
        }
        .foregroundStyle(snapshot.level(of: d)?.text ?? .primary)
    }

    static func batterySymbol(_ percent: Int) -> String {
        switch percent {
        case ..<13: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }

    /// 툴팁과 VoiceOver용 설명. 마우스가 여러 대일 때 이름으로 구분할 수 있다.
    public static func summary(_ snapshot: Snapshot) -> String {
        let lines = snapshot.devices.filter(\.isConnected).map { "\($0.name) \($0.percent)%" }
        return lines.isEmpty ? "연결된 기기 없음" : lines.joined(separator: "\n")
    }
}

/// 메뉴바 항목을 클릭하면 펼쳐지는 화면.
public struct PanelView: View {
    let snapshot: Snapshot
    let notice: String?
    let isRefreshing: Bool
    let refresh: () -> Void
    let openSettings: () -> Void
    let quit: () -> Void

    public init(snapshot: Snapshot, notice: String?, isRefreshing: Bool, refresh: @escaping () -> Void,
                openSettings: @escaping () -> Void, quit: @escaping () -> Void) {
        self.snapshot = snapshot
        self.notice = notice
        self.isRefreshing = isRefreshing
        self.refresh = refresh
        self.openSettings = openSettings
        self.quit = quit
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if snapshot.devices.isEmpty {
                Text(snapshot.hidden.isEmpty ? "표시할 기기가 없습니다.\n마우스나 키보드를 켜고 새로고침하세요."
                    : "모든 기기를 숨겼습니다.\n설정에서 표시할 기기를 켜세요.")
                    .font(.callout).foregroundStyle(.secondary).padding(16)
            }
            VStack(spacing: 16) {
                ForEach(snapshot.devices) { row($0) }
            }
            .padding(snapshot.devices.isEmpty ? 0 : 16)
            if let notice {
                Label(notice, systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 16).padding(.bottom, 12)
            }
            Divider()
            footer
        }
        .frame(width: 320)
    }

    private func row(_ d: Device) -> some View {
        let level = snapshot.level(of: d)
        return HStack(alignment: .top, spacing: 10) {
            DeviceIcon(device: d).font(.system(size: 16)).frame(width: 24, height: 20)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(d.name).lineLimit(1)
                        Text(d.detail(fullThreshold: snapshot.fullThreshold)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    PercentText(device: d, level: level).fontWeight(.medium)
                }
                Meter(device: d, level: level)
            }
        }
        .opacity(d.isConnected ? 1 : 0.5)
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Text("\(snapshot.updatedAt.formatted(date: .omitted, time: .shortened)) 업데이트")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            button("새로고침", "arrow.clockwise", refresh).disabled(isRefreshing)
            button("설정", "gearshape", openSettings)
            button("종료", "power", quit)
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
    }

    private func button(_ label: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 20, height: 20).contentShape(Rectangle()) }
            .buttonStyle(.borderless).help(label).accessibilityLabel(label)
    }
}

public struct SmallWidgetView: View {
    let snapshot: Snapshot?
    let now: Date
    public init(snapshot: Snapshot?, now: Date) { self.snapshot = snapshot; self.now = now }

    public var body: some View {
        if let snapshot, let d = snapshot.lowest {
            let level = snapshot.level(of: d)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    DeviceIcon(device: d).font(.system(size: 20))
                    Spacer()
                    StaleMark(snapshot: snapshot, now: now)
                }
                Spacer(minLength: 0)
                PercentText(device: d, level: level).font(.system(size: 34, weight: .medium))
                Text(d.name).font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.75)
                    .padding(.top, 2).padding(.bottom, 8)
                Meter(device: d, level: level)
            }
            .opacity(d.isConnected ? 1 : 0.5)
        } else { EmptyWidgetView() }
    }
}

public struct MediumWidgetView: View {
    let snapshot: Snapshot?
    let now: Date
    public init(snapshot: Snapshot?, now: Date) { self.snapshot = snapshot; self.now = now }

    public var body: some View {
        if let snapshot, !snapshot.devices.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(snapshot.devices.prefix(4)) { d in
                    let level = snapshot.level(of: d)
                    HStack(spacing: 8) {
                        DeviceIcon(device: d).font(.system(size: 15)).frame(width: 22)
                        Text(d.name).font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer(minLength: 4)
                        Meter(device: d, level: level).frame(width: 56)
                        PercentText(device: d, level: level).font(.system(size: 13, weight: .medium))
                            .frame(width: 48, alignment: .trailing)
                    }
                    .frame(maxHeight: .infinity)
                    .opacity(d.isConnected ? 1 : 0.5)
                }
                StaleMark(snapshot: snapshot, now: now)
            }
        } else { EmptyWidgetView() }
    }
}

/// 앱이 꺼져 값이 오래됐을 때만 마지막 확인 시각을 보여준다.
struct StaleMark: View {
    static let limit: TimeInterval = 45 * 60
    let snapshot: Snapshot
    let now: Date
    var body: some View {
        if now.timeIntervalSince(snapshot.updatedAt) >= Self.limit {
            Text("\(snapshot.updatedAt.formatted(date: .omitted, time: .shortened)) 기준")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
    }
}

struct EmptyWidgetView: View {
    var body: some View {
        Text("lowbluebattery 앱을 실행하면 배터리가 표시됩니다.")
            .font(.system(size: 12)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
