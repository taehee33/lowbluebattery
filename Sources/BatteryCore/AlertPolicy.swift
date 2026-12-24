import Foundation

public enum BatteryAlert: Equatable, Sendable {
    case low(Device)
    case full(Device)
}

/// 같은 상태로 알림이 반복되지 않도록 이미 알린 기기를 기억한다.
public struct AlertPolicy: Codable, Equatable, Sendable {
    private var lowNotified: Set<String> = []
    private var fullNotified: Set<String> = []
    /// 기준 근처에서 값이 오르내려도 다시 울리지 않게 하는 여유.
    static let rearmMargin = 5

    public init() {}

    public mutating func evaluate(_ devices: [Device], threshold: Int,
                                  fullThreshold: Int = Snapshot.standardFullThreshold) -> [BatteryAlert] {
        var alerts: [BatteryAlert] = []
        for d in devices where d.isConnected {
            if d.isLow(threshold: threshold) {
                if lowNotified.insert(d.id).inserted { alerts.append(.low(d)) }
            } else if (d.isCharging && !d.isChargingEstimated) || d.percent >= threshold + Self.rearmMargin {
                lowNotified.remove(d.id)
            }
            if d.isChargeComplete(threshold: fullThreshold) {
                if fullNotified.insert(d.id).inserted { alerts.append(.full(d)) }
            } else if d.percent < fullThreshold - Self.rearmMargin {
                fullNotified.remove(d.id)
            }
        }
        return alerts
    }
}
