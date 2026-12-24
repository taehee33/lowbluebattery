import SwiftUI
import XCTest
@testable import BatteryCore

final class BatteryCoreTests: XCTestCase {
    private func device(_ id: String, _ percent: Int, charging: Bool = false, full: Bool = false,
                        vendor: Int = Device.logitechVendorID, seen: Date = .now) -> Device {
        Device(id: id, name: id, kind: .mouse, percent: percent, isCharging: charging, isFull: full,
               connection: "블루투스", vendorID: vendor, lastSeen: seen)
    }

    func testParsesGHubReplies() throws {
        let list = Data("""
        {"path":"/devices/list","payload":{"deviceInfos":[
          {"id":"dev1","pid":16568,"state":"ACTIVE","deviceType":"MOUSE","displayName":"PRO X","givenName":"","connectionType":"WIRELESS","displayConnectionType":"LIGHTSPEED"},
          {"unexpected":true},
          {"id":"dev2","pid":45928,"state":"NOT_CONNECTED","deviceType":"KEYBOARD","displayName":"G715"}]}}
        """.utf8)
        let infos = GHubSource.parseDeviceList(list)
        XCTAssertEqual(infos.map(\.id), ["dev1"])
        let battery = Data(#"{"payload":{"percentage":22,"mileage":4.16,"charging":false,"fullyCharged":false}}"#.utf8)
        let d = try XCTUnwrap(GHubSource.parseBattery(battery, info: infos[0]))
        XCTAssertEqual(d.percent, 22)
        XCTAssertEqual(d.detail(), "LIGHTSPEED · 약 4시간 남음")
        XCTAssertNil(GHubSource.parseBattery(Data(#"{"result":{"code":"NO_SUCH_PATH"}}"#.utf8), info: infos[0]))
    }

    func testAccessoryKindIgnoresMacOSCategory() {
        let raw: [String: Any] = ["Type": "Accessory Source", "Name": "G715", "Current Capacity": 59, "Max Capacity": 100,
                                  "Vendor ID": 1133, "Product ID": 45928, "Accessory Category": "Mouse",
                                  "Transport Type": "Bluetooth LE"]
        let d = AccessorySource.parse(raw) { _, _ in 6 }
        XCTAssertEqual(d?.kind, .keyboard)
        XCTAssertEqual(d?.id, "1133-45928")
        XCTAssertNil(AccessorySource.parse(["Type": "InternalBattery", "Name": "x", "Current Capacity": 1]) { _, _ in nil })
    }

    func testMergeDeduplicatesAndKeepsDisconnected() {
        let now = Date.now
        var fromHub = device("a", 40); fromHub.name = "hub"
        let merged = DeviceMerger.merge(
            ghub: [fromHub], accessories: [device("a", 41), device("b", 10), device("apple", 5, vendor: 76)],
            previous: [device("gone", 1, seen: now.addingTimeInterval(-3600)), device("old", 1, seen: now.addingTimeInterval(-90000))],
            now: now)
        XCTAssertEqual(merged.map(\.id), ["apple", "b", "a", "gone"])
        XCTAssertEqual(merged[2].name, "hub")
        XCTAssertFalse(merged[3].isConnected)
    }

    func testAlertsFireOnceAndRearm() {
        var p = AlertPolicy()
        XCTAssertEqual(p.evaluate([device("m", 25)], threshold: 25).count, 1)
        XCTAssertEqual(p.evaluate([device("m", 24)], threshold: 25).count, 0)
        XCTAssertEqual(p.evaluate([device("m", 26)], threshold: 25).count, 0)
        XCTAssertEqual(p.evaluate([device("m", 25)], threshold: 25).count, 0, "기준 근처에서 반복되면 안 된다")
        XCTAssertEqual(p.evaluate([device("m", 20, charging: true)], threshold: 25).count, 0)
        XCTAssertEqual(p.evaluate([device("m", 100, charging: true, full: true)], threshold: 25).count, 1)
        XCTAssertEqual(p.evaluate([device("m", 100, charging: true, full: true)], threshold: 25).count, 0)
        XCTAssertEqual(p.evaluate([device("m", 25)], threshold: 25).count, 1)
    }

    func testAppearanceOverridesSymbolAndOldDataStillLoads() throws {
        var d = device("m", 50)
        XCTAssertEqual(d.symbol, "computermouse")
        let old = try JSONEncoder().encode(d)
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("appearance"))
        XCTAssertNil(try JSONDecoder().decode(Device.self, from: old).appearance)
        d.appearance = DeviceAppearance(symbol: "magicmouse.fill", tint: .blue)
        XCTAssertEqual(d.symbol, "magicmouse.fill")
        XCTAssertEqual(try JSONDecoder().decode(Device.self, from: JSONEncoder().encode(d)), d)
        for choice in DeviceSymbol.choices {
            XCTAssertNotNil(NSImage(systemSymbolName: choice.symbol, accessibilityDescription: nil), choice.symbol)
        }
    }

    func testAppleDevicesGetTheirOwnIcons() throws {
        func parse(_ name: String, _ usage: Int?, part: String? = nil) throws -> Device {
            var raw: [String: Any] = ["Type": "Accessory Source", "Name": name, "Current Capacity": 80, "Max Capacity": 100,
                                      "Vendor ID": 76, "Product ID": 804]
            raw["Part Identifier"] = part
            return try XCTUnwrap(AccessorySource.parse(raw) { _, _ in usage })
        }
        XCTAssertEqual(try parse("태희의 Magic Trackpad", 2).symbol, "rectangle.and.hand.point.up.left")
        XCTAssertEqual(try parse("Magic Mouse", 2).symbol, "magicmouse")
        XCTAssertEqual(try parse("AirPods Pro", nil).kind, .headset)
        XCTAssertNotEqual(try parse("AirPods", nil, part: "Left").id, try parse("AirPods", nil, part: "Right").id)
    }

    func testChargeEstimate() {
        let start = Date.now
        func run(_ values: [(minute: Double, percent: Int)]) -> Device {
            var e = ChargeEstimator()
            return values.map { e.apply(to: [device("k", $0.percent)], now: start.addingTimeInterval($0.minute * 60))[0] }.last!
        }
        XCTAssertTrue(run([(0, 59), (10, 62)]).isChargingEstimated)
        XCTAssertEqual(run([(0, 59), (10, 62)]).detail(), "블루투스 · 충전 중(추정)")
        XCTAssertFalse(run([(0, 59), (10, 60)]).isCharging, "1%p는 오차로 본다")
        XCTAssertFalse(run([(0, 59), (10, 62), (15, 61)]).isCharging, "떨어지면 충전이 끝난 것")
        XCTAssertFalse(run([(0, 59), (10, 62), (45, 62)]).isCharging, "30분 동안 오르지 않으면 끝난 것")
        var e = ChargeEstimator()
        _ = e.apply(to: [device("k", 50)], now: start)
        _ = e.apply(to: [], now: start.addingTimeInterval(60))
        XCTAssertFalse(e.apply(to: [device("k", 90)], now: start.addingTimeInterval(120))[0].isCharging, "끊겼다 붙으면 새로 관찰")
        var known = device("k", 80, charging: true)
        known = e.apply(to: [known], now: start.addingTimeInterval(180))[0]
        XCTAssertFalse(known.isChargingEstimated)
    }

    func testEstimatedChargingDoesNotRepeatLowAlert() {
        var p = AlertPolicy()
        XCTAssertEqual(p.evaluate([device("m", 20)], threshold: 25).count, 1)
        var guess = device("m", 22, charging: true); guess.isChargingEstimated = true
        XCTAssertEqual(p.evaluate([guess], threshold: 25).count, 0)
        XCTAssertEqual(p.evaluate([device("m", 21)], threshold: 25).count, 0)
    }

    func testTintKeepsOldFormatAndStoresCustomColor() throws {
        let old = try JSONDecoder().decode(DeviceAppearance.self, from: Data(#"{"tint":"purple"}"#.utf8))
        XCTAssertEqual(old.tint, .purple)
        let custom = try XCTUnwrap(DeviceTint(NSColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1)))
        XCTAssertEqual(custom.rawValue, "#FF8000")
        XCTAssertTrue(custom.isCustom)
        XCTAssertEqual(DeviceTint(custom.nsColor), custom)
        let saved = try JSONEncoder().encode(DeviceAppearance(tint: custom))
        XCTAssertEqual(String(decoding: saved, as: UTF8.self), ##"{"tint":"#FF8000"}"##)
        XCTAssertEqual(try JSONDecoder().decode(DeviceAppearance.self, from: saved).tint, custom)
        XCTAssertEqual(DeviceTint(rawValue: "#-12345").nsColor.alphaComponent, NSColor.labelColor.alphaComponent)
    }

    func testFullThreshold() throws {
        let charging = device("m", 80, charging: true)
        XCTAssertEqual(charging.detail(fullThreshold: 80), "블루투스 · 충전 완료")
        XCTAssertEqual(charging.detail(fullThreshold: 85), "블루투스 · 충전 중")
        XCTAssertEqual(device("m", 90).detail(fullThreshold: 80), "블루투스", "충전 중이 아니면 완료가 아니다")
        var p = AlertPolicy()
        XCTAssertEqual(p.evaluate([device("m", 79, charging: true)], threshold: 25, fullThreshold: 80), [])
        XCTAssertEqual(p.evaluate([charging], threshold: 25, fullThreshold: 80), [.full(charging)])
        XCTAssertEqual(p.evaluate([device("m", 95, charging: true)], threshold: 25, fullThreshold: 80), [])
        XCTAssertEqual(p.evaluate([device("m", 74)], threshold: 25, fullThreshold: 80), [])
        XCTAssertEqual(p.evaluate([charging], threshold: 25, fullThreshold: 80).count, 1)
    }

    func testHoursLeftToggleAndSource() throws {
        let info = GHubSource.parseDeviceList(Data(#"{"payload":{"deviceInfos":[{"id":"d","pid":1,"deviceType":"MOUSE","displayName":"M","displayConnectionType":"LIGHTSPEED"}]}}"#.utf8))[0]
        func parse(_ fields: String) throws -> Device {
            try XCTUnwrap(GHubSource.parseBattery(Data(#"{"payload":{"percentage":97,\#(fields)}}"#.utf8), info: info))
        }
        var d = try parse(#""mileage":18.36,"batteryMileageSupport":"MILEAGE_SUPPORTED""#)
        XCTAssertEqual(d.detail(), "LIGHTSPEED · 약 18시간 남음")
        XCTAssertEqual(d.sourceNote, "출처: G HUB")
        d.hidesHoursLeft = true
        XCTAssertEqual(d.detail(), "LIGHTSPEED")
        XCTAssertEqual(try JSONDecoder().decode(Device.self, from: JSONEncoder().encode(d)), d)
        let charging = try parse(#""mileage":18.36,"charging":true"#)
        XCTAssertNotNil(charging.hoursLeft, "충전 중에도 설정 항목이 남아 있어야 한다")
        XCTAssertEqual(charging.detail(), "LIGHTSPEED · 충전 중")
        XCTAssertNil(try parse(#""mileage":0,"batteryMileageSupport":"MILEAGE_NOT_SUPPORTED""#).hoursLeft)
        let keyboard = AccessorySource.parse(["Type": "Accessory Source", "Name": "G715", "Current Capacity": 68]) { _, _ in 6 }
        XCTAssertEqual(keyboard?.sourceNote, "출처: macOS 블루투스 정보 · 남은 시간은 제공하지 않음")
        XCTAssertNil(device("old", 50).sourceNote)
    }

    func testLevels() throws {
        var s = Snapshot(devices: [], lowThreshold: 25, mediumThreshold: 50, updatedAt: .now)
        XCTAssertEqual([25, 26, 50, 51].map { s.level(of: device("m", $0)) }, [.low, .medium, .medium, .high])
        XCTAssertEqual(s.level(of: device("m", 10, charging: true)), .low, "충전 중에도 잔량대로 표시한다")
        XCTAssertEqual(try JSONDecoder().decode(Snapshot.self, from: JSONEncoder().encode(s)), s)
        s.mediumThreshold = nil
        XCTAssertEqual([25, 26, 90].map { s.level(of: device("m", $0)) }, [.low, nil, nil])
        XCTAssertNil(s.level(of: device("m", 10, charging: true)))
        XCTAssertEqual(try JSONDecoder().decode(Snapshot.self, from: JSONEncoder().encode(s)), s)
    }

    @MainActor func testPercentInput() {
        XCTAssertEqual(PercentField.parse("83", in: 60...100), 83)
        XCTAssertEqual(PercentField.parse(" 80% ", in: 60...100), 80)
        XCTAssertEqual(PercentField.parse("1", in: 60...100), 60)
        XCTAssertEqual(PercentField.parse("99999999999999999999999", in: 60...100), 100)
        XCTAssertEqual(PercentField.parse("-3", in: 5...50), 5)
        for bad in ["", "abc", "nan", "inf"] { XCTAssertNil(PercentField.parse(bad, in: 5...50), bad) }
    }

    func testSnapshotWithoutFullThresholdStillLoads() throws {
        let s = Snapshot(devices: [device("m", 50)], lowThreshold: 25, fullThreshold: 80, updatedAt: .now)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as? [String: Any])
        XCTAssertEqual(json.removeValue(forKey: "fullThreshold") as? Int, 80)
        let old = try JSONDecoder().decode(Snapshot.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(old.fullThreshold, 100)
        XCTAssertEqual(old.devices, s.devices)
    }

    func testDefaultStyleIsAllDevices() { XCTAssertEqual(BarStyle.standard, .all) }

    /// DB_RENDER_DIR을 주면 화면을 PNG로 저장해 눈으로 확인할 수 있다.
    @MainActor func testRenderScreens() throws {
        guard let dir = ProcessInfo.processInfo.environment["DB_RENDER_DIR"] else { throw XCTSkip("DB_RENDER_DIR 없음") }
        var gone = Device(id: "4", name: "MX Keys", kind: .keyboard, percent: 80, connection: "블루투스", lastSeen: .now.addingTimeInterval(-7200))
        gone.isConnected = false
        var s = Snapshot(devices: [
            Device(id: "1", name: "PRO X SUPERLIGHT 2 DEX", kind: .mouse, percent: 21, connection: "LIGHTSPEED", hoursLeft: 4),
            Device(id: "2", name: "G715 Keyboard", kind: .keyboard, percent: 59, isCharging: true, connection: "블루투스"),
            Device(id: "3", name: "MX Master 3S", kind: .mouse, percent: 60, connection: "블루투스"), gone,
        ], lowThreshold: 25, updatedAt: .now)
        s.devices[0].appearance = DeviceAppearance(symbol: "computermouse.fill", tint: .purple)
        s.devices[2].appearance = DeviceAppearance(symbol: "magicmouse.fill", tint: DeviceTint(rawValue: "#FF6FB5"))
        s.fullThreshold = 55
        s.mediumThreshold = 59
        for scheme in [ColorScheme.light, .dark] {
            let view = VStack(alignment: .leading, spacing: 20) {
                ForEach(BarStyle.allCases) { BarLabel(snapshot: s, style: $0) }
                HStack { ForEach(DeviceTint.presets) { Circle().fill($0.color).frame(width: 18) }; Circle().fill(.red).frame(width: 18) }.frame(height: 18)
                PanelView(snapshot: s, notice: "G HUB에 연결할 수 없어 블루투스 기기만 갱신했습니다.", isRefreshing: false, refresh: {}, openSettings: {}, quit: {})
                HStack { ForEach(s.devices.prefix(3)) { AppearancePicker(device: $0) { _ in }.border(.gray) } }
                SmallWidgetView(snapshot: s, now: .now.addingTimeInterval(3600)).padding(16).frame(width: 158, height: 158).border(.gray)
                MediumWidgetView(snapshot: s, now: .now).padding(16).frame(width: 338, height: 158).border(.gray)
            }
            .padding(20).background(scheme == .dark ? Color.black : .white).environment(\.colorScheme, scheme)
            let r = ImageRenderer(content: view); r.scale = 2
            let png = try XCTUnwrap(r.nsImage?.tiffRepresentation.flatMap(NSBitmapImageRep.init)?.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(scheme).png"))
        }
    }
}
