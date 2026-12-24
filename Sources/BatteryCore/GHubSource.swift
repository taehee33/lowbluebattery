import Foundation

/// G HUB가 이 Mac 안에서만 여는 WebSocket(127.0.0.1:9010)에서 배터리를 읽는다.
/// 공식 문서가 없는 인터페이스라 G HUB 업데이트로 바뀔 수 있다. GET 조회만 한다.
public enum GHubSource {
    public enum Failure: Error { case timeout, badResponse }

    public static func read(timeout: TimeInterval = 5) async throws -> [Device] {
        var request = URLRequest(url: URL(string: "ws://127.0.0.1:9010")!)
        request.setValue("json", forHTTPHeaderField: "Sec-WebSocket-Protocol")
        request.setValue("file://", forHTTPHeaderField: "Origin")
        let socket = URLSession.shared.webSocketTask(with: request)
        socket.maximumMessageSize = 16 * 1024 * 1024
        socket.resume()
        // 소켓을 닫으면 대기 중인 receive도 오류로 끝난다.
        let watchdog = Task {
            try await Task.sleep(for: .seconds(timeout))
            socket.cancel(with: .goingAway, reason: nil)
        }
        defer {
            watchdog.cancel()
            socket.cancel(with: .normalClosure, reason: nil)
        }

        let list = try await get("/devices/list", on: socket)
        var devices: [Device] = []
        for info in parseDeviceList(list) {
            let battery = try await get("/battery/\(info.id)/state", on: socket)
            if let d = parseBattery(battery, info: info) { devices.append(d) }
        }
        return DeviceMerger.uniqued(devices)
    }

    private static func get(_ path: String, on socket: URLSessionWebSocketTask) async throws -> Data {
        let body = try JSONSerialization.data(withJSONObject: ["msgId": path, "verb": "GET", "path": path])
        try await socket.send(.string(String(decoding: body, as: UTF8.self)))
        // 요청과 무관한 알림이 섞여 오므로 같은 경로의 응답만 고른다.
        while true {
            let data: Data
            switch try await socket.receive() {
            case .string(let s): data = Data(s.utf8)
            case .data(let d): data = d
            @unknown default: continue
            }
            if let head = try? JSONDecoder().decode(Header.self, from: data), head.path == path { return data }
        }
    }

    private struct Header: Decodable { let path: String? }

    struct Info: Decodable {
        let id: String
        let pid: Int
        let state: String?
        let deviceType: String?
        let displayName: String?
        let givenName: String?
        let connectionType: String?
        let displayConnectionType: String?
    }

    private struct ListReply: Decodable {
        struct Payload: Decodable { let deviceInfos: [Lossy]? }
        /// 형식이 다른 기기 하나 때문에 전체를 버리지 않는다.
        struct Lossy: Decodable {
            let value: Info?
            init(from decoder: Decoder) throws { value = try? Info(from: decoder) }
        }
        let payload: Payload?
    }

    private struct BatteryReply: Decodable {
        struct Payload: Decodable {
            let percentage: Double?
            let mileage: Double?
            let batteryMileageSupport: String?
            let charging: Bool?
            let fullyCharged: Bool?
        }
        let payload: Payload?
    }

    static func parseDeviceList(_ data: Data) -> [Info] {
        let reply = try? JSONDecoder().decode(ListReply.self, from: data)
        return (reply?.payload?.deviceInfos ?? []).compactMap(\.value).filter { $0.state != "NOT_CONNECTED" }
    }

    static func parseBattery(_ data: Data, info: Info) -> Device? {
        guard let p = (try? JSONDecoder().decode(BatteryReply.self, from: data))?.payload,
              let percent = p.percentage else { return nil }
        let name = [info.givenName, info.displayName].compactMap { $0 }.first { !$0.isEmpty } ?? "로지텍 기기"
        let kind: DeviceKind = switch info.deviceType {
        case "MOUSE": .mouse
        case "KEYBOARD": .keyboard
        case "HEADSET": .headset
        default: .guess(fromName: name)
        }
        let full = p.fullyCharged ?? false
        let charging = (p.charging ?? false) || full
        let connection = switch info.connectionType {
        case "BLE", "BLUETOOTH": "블루투스"
        case "WIRED", "USB": "USB 케이블"
        default: info.displayConnectionType == "LIGHTSPEED" ? "LIGHTSPEED" : "무선 수신기"
        }
        // 충전 중에도 남겨 두어야 설정에서 남은 시간을 주는 기기인지 알 수 있다.
        let hours = p.batteryMileageSupport == "MILEAGE_NOT_SUPPORTED" ? nil : p.mileage
        return Device(id: "\(Device.logitechVendorID)-\(info.pid)", name: name, kind: kind,
                      percent: Int(percent.rounded()), isCharging: charging, isFull: full,
                      connection: connection, hoursLeft: hours, source: .ghub)
    }
}
