import BatteryCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: BatteryModel
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("메뉴바") {
                Picker("표시 방식", selection: $model.barStyle) {
                    ForEach(BarStyle.allCases) { style in
                        HStack(spacing: 12) {
                            Text(style.title)
                            BarLabel(snapshot: model.snapshot, style: style)
                        }
                        .tag(style)
                    }
                }
                .pickerStyle(.radioGroup)
            }
            if !model.snapshot.all.isEmpty {
                Section {
                    ForEach(model.snapshot.all.sorted { $0.name < $1.name }) { device in
                        DeviceSettingRow(device: device, isShown: Binding(
                            get: { model.isShown(device.id) }, set: { model.setShown($0, for: device.id) }
                        ), showsHoursLeft: Binding(
                            get: { model.showsHoursLeft(device.id) }, set: { model.setShowsHoursLeft($0, for: device.id) }
                        )) { model.editAppearance(of: device.id, $0) }
                    }
                } header: { Text("기기") } footer: {
                    Text("끈 기기는 메뉴바, 위젯, 알림에서 빠집니다.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("배터리 기준과 알림") {
                Toggle(isOn: $model.showsLevels) {
                    Text("잔량에 따라 초록, 노랑, 빨강으로 표시")
                    Text(model.showsLevels ? "노란색 기준보다 높으면 초록색입니다." : "부족한 기기만 빨간색으로 표시합니다.").font(.caption)
                }
                PercentField("빨간색으로 표시", suffix: "이하", value: $model.lowThreshold, in: 5...50)
                if model.showsLevels {
                    PercentField("노란색으로 표시", suffix: "이하", value: $model.mediumThreshold,
                                 in: (model.lowThreshold + Snapshot.levelGap)...95)
                }
                PercentField("충전 완료로 표시", suffix: "이상", value: $model.fullThreshold, in: 60...100)
                Toggle("배터리 부족과 충전 완료 알림 받기", isOn: $model.alertsEnabled)
            }
            Section("일반") {
                Toggle("로그인할 때 자동으로 실행", isOn: Binding(get: { launchAtLogin }, set: setLogin))
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "자동 실행 설정을 바꾸지 못했습니다: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
        if on, SMAppService.mainApp.status == .requiresApproval {
            loginError = "시스템 설정 > 일반 > 로그인 항목에서 허용해 주세요."
        }
    }
}
