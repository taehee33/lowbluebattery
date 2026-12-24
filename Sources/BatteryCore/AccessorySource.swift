import Foundation
import IOKit
import IOKit.ps

/// macOS가 이미 알고 있는 블루투스 액세서리 배터리를 읽는다(`pmset -g accps`와 같은 값).
/// IOPSCopyPowerSourcesByType은 공개 헤더에 없어 실행 중에 찾고, 없으면 빈 목록을 돌려준다.
public enum AccessorySource {
    private typealias CopyByType = @convention(c) (Int32) -> Unmanaged<CFTypeRef>?
    private static let accessoryType: Int32 = 4

    public static func read() -> [Device] {
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let symbol = dlsym(rtldDefault, "IOPSCopyPowerSourcesByType"),
              let blob = unsafeBitCast(symbol, to: CopyByType.self)(accessoryType)?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return [] }
        let devices = list.compactMap { source -> Device? in
            guard let d = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any]
            else { return nil }
            return parse(d, usage: hidUsage)
        }
        return DeviceMerger.uniqued(devices)
    }

    static func parse(_ d: [String: Any], usage: (Int, Int) -> Int?) -> Device? {
        guard d["Type"] as? String == "Accessory Source",
              var name = d["Name"] as? String,
              let current = d["Current Capacity"] as? Int else { return nil }
        let maximum = d["Max Capacity"] as? Int ?? 100
        let vendor = d["Vendor ID"] as? Int ?? 0
        let product = d["Product ID"] as? Int ?? 0
        let percent = maximum > 0 ? current * 100 / maximum : current
        let charging = d["Is Charging"] as? Bool ?? false
        let kind = kind(name: name, category: d["Accessory Category"] as? String ?? "", usage: usage(vendor, product))
        // AirPods처럼 한 기기가 여러 배터리로 나뉘면 어느 쪽인지 이름에 붙인다.
        switch d["Part Identifier"] as? String {
        case "Left": name += " (왼쪽)"
        case "Right": name += " (오른쪽)"
        case "Case": name += " (케이스)"
        default: break
        }
        let isLogitech = vendor == Device.logitechVendorID
        return Device(id: isLogitech ? "\(vendor)-\(product)" : "\(vendor)-\(product)-\(name)",
                      name: name, kind: kind, percent: percent, isCharging: charging,
                      isFull: d["Is Charged"] as? Bool ?? false,
                      connection: (d["Transport Type"] as? String)?.hasPrefix("Bluetooth") == false ? "유선" : "블루투스",
                      vendorID: vendor, source: .macOS)
    }

    /// macOS는 G715 키보드도 "Mouse"로 분류하므로 HID 용도를 먼저 보고 분류는 마지막에 쓴다.
    /// 트랙패드는 HID에서 마우스로 나오므로 그보다 앞서 가린다.
    private static func kind(name: String, category: String, usage: Int?) -> DeviceKind {
        let named = DeviceKind.guess(fromName: name)
        if named == .trackpad || category.contains("Trackpad") { return .trackpad }
        if usage == 2 { return .mouse }
        if usage == 6 { return .keyboard }
        return named == .other ? .guess(fromName: category) : named
    }

    /// 레지스트리 속성만 읽으므로 입력 모니터링 권한이 필요 없다.
    private static func hidUsage(vendor: Int, product: Int) -> Int? {
        // 제조사 정보가 없으면 엉뚱한 내장 장치와 맞을 수 있다.
        guard vendor != 0, let match = IOServiceMatching("IOHIDDevice") as NSMutableDictionary? else { return nil }
        match["VendorID"] = vendor
        match["ProductID"] = product
        let service = IOServiceGetMatchingService(kIOMainPortDefault, match)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        func int(_ key: String) -> Int? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
        }
        return int("PrimaryUsagePage") == 1 ? int("PrimaryUsage") : nil
    }
}
