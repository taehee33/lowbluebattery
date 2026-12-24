import Foundation

public enum DeviceKind: String, Codable, Sendable {
    case mouse, keyboard, trackpad, headset, other

    public var symbol: String {
        switch self {
        case .mouse: "computermouse"
        case .keyboard: "keyboard"
        case .trackpad: "rectangle.and.hand.point.up.left"
        case .headset: "headphones"
        case .other: "dot.radiowaves.left.and.right"
        }
    }

    public static func guess(fromName name: String) -> DeviceKind {
        let n = name.lowercased()
        if n.contains("trackpad") || n.contains("트랙패드") { return .trackpad }
        if n.contains("keyboard") || n.contains("keys") || n.contains("키보드") { return .keyboard }
        if n.contains("mouse") || n.contains("master") || n.contains("anywhere") || n.contains("마우스") { return .mouse }
        if n.contains("headset") || n.contains("headphone") || n.contains("airpods") || n.contains("beats") { return .headset }
        return .other
    }
}

/// 배터리 값을 읽어온 곳.
public enum BatterySource: String, Codable, Sendable {
    case ghub, macOS
    public var title: String {
        switch self {
        case .ghub: "G HUB"
        case .macOS: "macOS 블루투스 정보"
        }
    }
}

public struct Device: Codable, Identifiable, Equatable, Sendable {
    public static let logitechVendorID = 0x046D
    static let appleVendorIDs = [0x004C, 0x05AC]

    public var id: String
    public var name: String
    public var kind: DeviceKind
    public var percent: Int
    public var isCharging: Bool
    /// 기기가 알려준 값이 아니라 잔량이 오르는 것을 보고 추정한 충전 상태인지.
    public var isChargingEstimated = false
    public var isFull: Bool
    public var connection: String
    /// G HUB가 지금의 소비 전력으로 계산한 남은 시간. 값을 주지 않는 기기는 nil이다.
    public var hoursLeft: Double?
    /// 사용자가 남은 시간을 껐으면 true.
    public var hidesHoursLeft: Bool?
    public var source: BatterySource?
    public var vendorID: Int
    public var lastSeen: Date
    public var isConnected: Bool
    public var appearance: DeviceAppearance?

    public init(id: String, name: String, kind: DeviceKind, percent: Int, isCharging: Bool = false,
                isFull: Bool = false, connection: String, hoursLeft: Double? = nil,
                vendorID: Int = Device.logitechVendorID, lastSeen: Date = .now, isConnected: Bool = true,
                source: BatterySource? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.percent = min(100, max(0, percent))
        self.isCharging = isCharging
        self.isFull = isFull
        self.connection = connection
        self.hoursLeft = hoursLeft
        self.vendorID = vendorID
        self.lastSeen = lastSeen
        self.isConnected = isConnected
        self.source = source
    }

    public var symbol: String {
        if let chosen = appearance?.symbol { return chosen }
        let isMagicMouse = kind == .mouse && Self.appleVendorIDs.contains(vendorID)
        return isMagicMouse ? "magicmouse" : kind.symbol
    }

    public func isLow(threshold: Int) -> Bool { !isCharging && percent <= threshold }

    /// 기기가 완충을 알렸거나, 충전 중에 사용자가 정한 기준에 닿았는지.
    public func isChargeComplete(threshold: Int) -> Bool { isFull || (isCharging && percent >= threshold) }

    public func detail(fullThreshold: Int = Snapshot.standardFullThreshold, now: Date = .now) -> String {
        guard isConnected else {
            let f = RelativeDateTimeFormatter()
            f.locale = Locale(identifier: "ko_KR")
            return "연결 안 됨 · \(f.localizedString(for: lastSeen, relativeTo: now)) 확인"
        }
        if isChargeComplete(threshold: fullThreshold) { return "\(connection) · 충전 완료" }
        if isCharging { return "\(connection) · \(isChargingEstimated ? "충전 중(추정)" : "충전 중")" }
        if hidesHoursLeft != true, let h = hoursLeft, h > 0 { return "\(connection) · \(Self.remaining(h))" }
        return connection
    }

    /// 설정에 보여주는 값의 출처.
    var sourceNote: String? {
        source.map { "출처: \($0.title)" + (hoursLeft == nil ? " · 남은 시간은 제공하지 않음" : "") }
    }

    static func remaining(_ hours: Double) -> String {
        if hours < 1 { return "1시간 미만 남음" }
        if hours < 48 { return "약 \(Int(hours.rounded()))시간 남음" }
        return "약 \(Int((hours / 24).rounded()))일 남음"
    }
}

/// 앱이 저장하고 위젯이 읽는 데이터.
public struct Snapshot: Codable, Equatable, Sendable {
    public static let standardFullThreshold = 100

    public var devices: [Device]
    /// 사용자가 숨긴 기기. 설정에서 다시 켤 수 있도록 함께 저장한다.
    public var hidden: [Device]
    public var lowThreshold: Int
    /// 이 값 이하는 노랑, 넘으면 초록으로 표시한다. nil이면 단계별 색을 쓰지 않는다.
    public var mediumThreshold: Int?
    public var fullThreshold: Int
    public var updatedAt: Date

    public var all: [Device] { devices + hidden }

    public init(devices: [Device], hidden: [Device] = [], lowThreshold: Int,
                mediumThreshold: Int? = nil, fullThreshold: Int = Snapshot.standardFullThreshold, updatedAt: Date) {
        self.devices = devices
        self.hidden = hidden
        self.lowThreshold = lowThreshold
        self.mediumThreshold = mediumThreshold
        self.fullThreshold = fullThreshold
        self.updatedAt = updatedAt
    }

    /// 나중에 추가된 기준이 없던 버전에서 저장한 파일도 읽는다.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        devices = try c.decode([Device].self, forKey: .devices)
        hidden = try c.decode([Device].self, forKey: .hidden)
        lowThreshold = try c.decode(Int.self, forKey: .lowThreshold)
        mediumThreshold = try c.decodeIfPresent(Int.self, forKey: .mediumThreshold)
        fullThreshold = try c.decodeIfPresent(Int.self, forKey: .fullThreshold) ?? Self.standardFullThreshold
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
    }

    public var lowest: Device? { devices.first(where: \.isConnected) ?? devices.first }
}

public enum DeviceMerger {
    /// 연결이 끊긴 기기를 목록에 남겨두는 시간.
    public static let keepDisconnected: TimeInterval = 24 * 60 * 60

    /// 같은 기기가 양쪽에 있으면 정보가 더 많은 G HUB 값을 쓴다.
    /// 이번에 보이지 않은 기기는 하루 동안 '연결 안 됨'으로 남긴다.
    public static func merge(ghub: [Device], accessories: [Device], previous: [Device],
                             now: Date = .now) -> [Device] {
        var byID: [String: Device] = [:]
        for d in previous where now.timeIntervalSince(d.lastSeen) < keepDisconnected {
            var old = d
            old.isConnected = false
            old.isCharging = false
            old.isChargingEstimated = false
            old.isFull = false
            byID[d.id] = old
        }
        for d in accessories { byID[d.id] = d }
        for d in ghub { byID[d.id] = d }
        return sorted(Array(byID.values))
    }

    /// 연결된 기기를 앞에, 그 안에서는 잔량이 낮은 기기를 앞에 둔다.
    public static func sorted(_ devices: [Device]) -> [Device] {
        devices.sorted {
            if $0.isConnected != $1.isConnected { return $0.isConnected }
            if $0.percent != $1.percent { return $0.percent < $1.percent }
            return $0.id < $1.id
        }
    }

    /// 같은 제품을 두 개 쓰는 경우 뒤에 번호를 붙여 구분한다.
    static func uniqued(_ devices: [Device]) -> [Device] {
        var seen: [String: Int] = [:]
        return devices.map { d in
            var d = d
            let n = seen[d.id, default: 0]
            seen[d.id] = n + 1
            if n > 0 { d.id += "#\(n + 1)" }
            return d
        }
    }
}
