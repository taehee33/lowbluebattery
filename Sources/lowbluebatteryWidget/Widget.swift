import BatteryCore
import SwiftUI
import WidgetKit

struct BatteryEntry: TimelineEntry {
    let date: Date
    let snapshot: Snapshot?
}

struct Provider: TimelineProvider {
    private static let sample = Snapshot(devices: [
        Device(id: "1", name: "무선 마우스", kind: .mouse, percent: 22, connection: ""),
        Device(id: "2", name: "무선 키보드", kind: .keyboard, percent: 59, connection: ""),
    ], lowThreshold: 25, updatedAt: .now)

    func placeholder(in context: Context) -> BatteryEntry { BatteryEntry(date: .now, snapshot: Self.sample) }

    func getSnapshot(in context: Context, completion: @escaping (BatteryEntry) -> Void) {
        let saved = SnapshotStore.load()
        completion(BatteryEntry(date: .now, snapshot: saved ?? (context.isPreview ? Self.sample : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BatteryEntry>) -> Void) {
        let snapshot = SnapshotStore.load()
        var entries = [BatteryEntry(date: .now, snapshot: snapshot)]
        // 앱이 꺼져 갱신이 끊기면 이 시점부터 '몇 시 기준'이 표시된다.
        let stale = Date.now.addingTimeInterval(46 * 60)
        entries.append(BatteryEntry(date: stale, snapshot: snapshot))
        completion(Timeline(entries: entries, policy: .after(.now.addingTimeInterval(60 * 60))))
    }
}

struct WidgetRoot: View {
    @Environment(\.widgetFamily) private var family
    let entry: BatteryEntry
    var body: some View {
        Group {
            if family == .systemSmall {
                SmallWidgetView(snapshot: entry.snapshot, now: entry.date)
            } else {
                MediumWidgetView(snapshot: entry.snapshot, now: entry.date)
            }
        }
        .containerBackground(.background, for: .widget)
    }
}

@main
struct BatteryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "lowbluebattery", provider: Provider()) { WidgetRoot(entry: $0) }
            .configurationDisplayName("기기 배터리")
            .description("무선 마우스, 키보드, 트랙패드의 배터리 잔량을 보여줍니다.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
