import Foundation

/// 충전 여부를 알려주지 않는 블루투스 기기의 충전을 잔량 변화로 추정한다.
/// 최근 30분 안에 2%p 이상 오르고 그 뒤로 떨어지지 않았으면 충전 중으로 본다.
/// 1%p는 측정 오차로 흔히 오르내려서 무시한다.
public struct ChargeEstimator: Sendable {
    static let window: TimeInterval = 30 * 60
    static let minimumRise = 2

    private struct Sample { let date: Date; let percent: Int }
    private var history: [String: [Sample]] = [:]

    public init() {}

    public mutating func apply(to devices: [Device], now: Date = .now) -> [Device] {
        // 연결이 끊겼던 기기는 처음부터 다시 관찰한다.
        let ids = Set(devices.map(\.id))
        history = history.filter { ids.contains($0.key) }
        return devices.map { device in
            var samples = history[device.id, default: []].filter { now.timeIntervalSince($0.date) <= Self.window }
            samples.append(Sample(date: now, percent: device.percent))
            history[device.id] = samples
            guard !device.isCharging, !device.isFull else { return device }
            let percents = samples.map(\.percent)
            guard let low = percents.min(), let high = percents.max(),
                  device.percent == high, high - low >= Self.minimumRise else { return device }
            var d = device
            d.isCharging = true
            d.isChargingEstimated = true
            return d
        }
    }
}
