import AppKit
import BatteryCore
import Combine
import UserNotifications
import WidgetKit

@MainActor
final class BatteryModel: ObservableObject {
    static let refreshInterval: TimeInterval = 60

    @Published private(set) var snapshot: Snapshot
    @Published private(set) var notice: String?
    @Published private(set) var isRefreshing = false

    @Published var barStyle: BarStyle { didSet { defaults.set(barStyle.rawValue, forKey: "barStyle") } }
    @Published var lowThreshold: Int {
        didSet {
            defaults.set(lowThreshold, forKey: "lowThreshold")
            snapshot.lowThreshold = lowThreshold
            if mediumThreshold < lowThreshold + Snapshot.levelGap { mediumThreshold = lowThreshold + Snapshot.levelGap }
            publishToWidget()
        }
    }
    /// 잔량에 따라 초록, 노랑, 빨강으로 표시할지.
    @Published var showsLevels: Bool {
        didSet {
            defaults.set(showsLevels, forKey: "showsLevels")
            snapshot.mediumThreshold = showsLevels ? mediumThreshold : nil
            publishToWidget()
        }
    }
    @Published var mediumThreshold: Int {
        didSet {
            defaults.set(mediumThreshold, forKey: "mediumThreshold")
            snapshot.mediumThreshold = showsLevels ? mediumThreshold : nil
            publishToWidget()
        }
    }
    @Published var fullThreshold: Int {
        didSet {
            defaults.set(fullThreshold, forKey: "fullThreshold")
            snapshot.fullThreshold = fullThreshold
            publishToWidget()
        }
    }
    @Published var alertsEnabled: Bool {
        didSet {
            defaults.set(alertsEnabled, forKey: "alertsEnabled")
            if alertsEnabled { requestNotificationPermission() }
        }
    }

    private var hiddenIDs: Set<String>
    private var hoursHiddenIDs: Set<String>
    private var estimator = ChargeEstimator()
    private var appearances: [String: DeviceAppearance]
    private let defaults = UserDefaults.standard
    private var alertPolicy: AlertPolicy
    private var widgetSnapshot: Snapshot?
    private var timer: Timer?
    private var refreshAgain = false

    init() {
        defaults.register(defaults: ["lowThreshold": 25, "mediumThreshold": 50, "showsLevels": true,
                                     "fullThreshold": Snapshot.standardFullThreshold,
                                     "alertsEnabled": true])
        let threshold = defaults.integer(forKey: "lowThreshold")
        let medium = max(defaults.integer(forKey: "mediumThreshold"), threshold + Snapshot.levelGap)
        let levels = defaults.bool(forKey: "showsLevels")
        let full = defaults.integer(forKey: "fullThreshold")
        barStyle = defaults.string(forKey: "barStyle").flatMap(BarStyle.init) ?? .standard
        lowThreshold = threshold
        mediumThreshold = medium
        showsLevels = levels
        fullThreshold = full
        alertsEnabled = defaults.bool(forKey: "alertsEnabled")
        let hidden = Set(defaults.stringArray(forKey: "hiddenDevices") ?? [])
        hiddenIDs = hidden
        let hoursHidden = Set(defaults.stringArray(forKey: "hoursHiddenDevices") ?? [])
        hoursHiddenIDs = hoursHidden
        let styles = defaults.data(forKey: "appearances")
            .flatMap { try? JSONDecoder().decode([String: DeviceAppearance].self, from: $0) } ?? [:]
        appearances = styles
        alertPolicy = defaults.data(forKey: "alertPolicy")
            .flatMap { try? JSONDecoder().decode(AlertPolicy.self, from: $0) } ?? AlertPolicy()
        var saved = SnapshotStore.load() ?? Snapshot(devices: [], lowThreshold: threshold, updatedAt: .now)
        saved.lowThreshold = threshold
        saved.mediumThreshold = levels ? medium : nil
        saved.fullThreshold = full
        snapshot = Self.arranged(saved, styles, hidden, hoursHidden)
    }

    func start() {
        if alertsEnabled { requestNotificationPermission() }
        let t = Timer(timeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        t.tolerance = 10
        RunLoop.main.add(t, forMode: .common)
        timer = t
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in await self?.refresh() } }
        Task { await refresh() }
    }

    func refresh() async {
        // 조회 중에 설정이 바뀌면 끝난 뒤 한 번 더 읽는다.
        guard !isRefreshing else { refreshAgain = true; return }
        isRefreshing = true
        repeat {
            refreshAgain = false
            await readOnce()
        } while refreshAgain
        isRefreshing = false
    }

    private func readOnce() async {
        var ghub: [Device] = []
        do {
            ghub = try await GHubSource.read()
            notice = nil
        } catch {
            // G HUB를 쓰지 않는 사람에게는 안내하지 않는다.
            let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.logi.ghub") != nil
            notice = installed ? "G HUB에 연결할 수 없어 블루투스 기기만 갱신했습니다." : nil
        }
        let accessories = await Task.detached { AccessorySource.read() }.value
        let devices = DeviceMerger.merge(ghub: ghub, accessories: estimator.apply(to: accessories),
                                         previous: snapshot.all)
        snapshot = Self.arranged(Snapshot(devices: devices, lowThreshold: lowThreshold,
                                          mediumThreshold: showsLevels ? mediumThreshold : nil,
                                          fullThreshold: fullThreshold, updatedAt: .now),
                                 appearances, hiddenIDs, hoursHiddenIDs)
        publishToWidget()
        sendAlerts()
    }

    func editAppearance(of id: String, _ edit: AppearanceEdit) {
        var appearance = appearances[id] ?? DeviceAppearance()
        edit(&appearance)
        appearances[id] = appearance == DeviceAppearance() ? nil : appearance
        defaults.set(try? JSONEncoder().encode(appearances), forKey: "appearances")
        rearrange()
    }

    func isShown(_ id: String) -> Bool { !hiddenIDs.contains(id) }

    func setShown(_ shown: Bool, for id: String) {
        if shown { hiddenIDs.remove(id) } else { hiddenIDs.insert(id) }
        defaults.set(hiddenIDs.sorted(), forKey: "hiddenDevices")
        rearrange()
    }

    func showsHoursLeft(_ id: String) -> Bool { !hoursHiddenIDs.contains(id) }

    func setShowsHoursLeft(_ shown: Bool, for id: String) {
        if shown { hoursHiddenIDs.remove(id) } else { hoursHiddenIDs.insert(id) }
        defaults.set(hoursHiddenIDs.sorted(), forKey: "hoursHiddenDevices")
        rearrange()
    }

    private func rearrange() {
        snapshot = Self.arranged(snapshot, appearances, hiddenIDs, hoursHiddenIDs)
        publishToWidget()
    }

    /// 고른 아이콘을 입히고 숨긴 기기를 따로 뺀다.
    private static func arranged(_ snapshot: Snapshot, _ appearances: [String: DeviceAppearance],
                                 _ hiddenIDs: Set<String>, _ hoursHiddenIDs: Set<String>) -> Snapshot {
        let styled = snapshot.all.map { d in
            var d = d
            d.appearance = appearances[d.id]
            d.hidesHoursLeft = hoursHiddenIDs.contains(d.id) ? true : nil
            return d
        }
        var result = snapshot
        result.devices = DeviceMerger.sorted(styled.filter { !hiddenIDs.contains($0.id) })
        result.hidden = DeviceMerger.sorted(styled.filter { hiddenIDs.contains($0.id) })
        return result
    }

    private func publishToWidget() {
        do { try SnapshotStore.save(snapshot) } catch {
            NSLog("lowbluebattery: 위젯 데이터 저장 실패: \(error)")
            return
        }
        // 위젯 갱신 횟수는 제한되므로 보이는 값이 바뀌었거나 오래됐을 때만 요청한다.
        if let last = widgetSnapshot, last.lowThreshold == snapshot.lowThreshold,
           last.mediumThreshold == snapshot.mediumThreshold,
           Self.visible(last) == Self.visible(snapshot),
           snapshot.updatedAt.timeIntervalSince(last.updatedAt) < 30 * 60 { return }
        widgetSnapshot = snapshot
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func visible(_ s: Snapshot) -> [String] {
        s.devices.map { "\($0.id)|\($0.name)|\($0.percent)|\($0.isCharging)|\($0.isConnected)|\($0.symbol)|\($0.appearance?.tint?.rawValue ?? "")" }
    }

    // MARK: 알림

    private func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, error in
            if let error { NSLog("lowbluebattery: 알림 권한 요청 실패: \(error)") }
        }
    }

    private func sendAlerts() {
        // 알림이 꺼져 있을 때는 상태를 기록하지 않아, 다시 켜면 현재 부족한 기기를 알려준다.
        guard alertsEnabled else { return }
        for alert in alertPolicy.evaluate(snapshot.devices, threshold: lowThreshold, fullThreshold: fullThreshold) {
            let content = UNMutableNotificationContent()
            content.sound = .default
            let id: String
            switch alert {
            case .low(let d):
                content.title = "\(d.name) 배터리 \(d.percent)%"
                content.body = "충전이 필요합니다."
                id = "low-\(d.id)"
            case .full(let d):
                content.title = "\(d.name) 충전 완료"
                content.body = "\(d.percent)%까지 충전됐습니다. 충전 케이블을 분리해도 됩니다."
                id = "full-\(d.id)"
            }
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
        }
        defaults.set(try? JSONEncoder().encode(alertPolicy), forKey: "alertPolicy")
    }
}
