import WidgetKit
import SwiftUI
import AlarmKit
import ActivityKit

// 小组件与主 App 不共享容器（无 App Groups），读不到用户班次设置，
// 显示引导；闹钟 Live Activity 正常工作。
struct ShiftEntry: TimelineEntry {
    let date: Date
    let shiftName: String?
    let alarmText: String?
}

struct ShiftProvider: TimelineProvider {
    private func loadConfig() -> ShiftConfig? {
        if let data = UserDefaults.standard.data(forKey: "shiftPlans.v4"),
           let plans = try? JSONDecoder().decode([ShiftPlan].self, from: data) {
            return (plans.first { $0.isDefault } ?? plans.first)?.config
        }
        guard let data = UserDefaults.standard.data(forKey: "shiftConfig.v3") else { return nil }
        return try? JSONDecoder().decode(ShiftConfig.self, from: data)
    }
    private func entry(for date: Date) -> ShiftEntry {
        if let cfg = loadConfig(), let s = ShiftEngine.shift(on: date, config: cfg) {
            return ShiftEntry(date: date, shiftName: s.name,
                              alarmText: s.alarmEnabled ? "闹钟 \(s.alarmText)" : "不响")
        }
        return ShiftEntry(date: date, shiftName: nil, alarmText: nil)
    }
    func placeholder(in context: Context) -> ShiftEntry { entry(for: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (ShiftEntry) -> Void) {
        completion(entry(for: Date()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ShiftEntry>) -> Void) {
        let cal = Calendar.current
        let entries = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: cal.startOfDay(for: Date())) }
            .map { entry(for: $0) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct ShiftWidgetView: View {
    var entry: ShiftEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.date, format: .dateTime.month().day().weekday(.abbreviated))
                .font(.caption).foregroundStyle(.secondary)
            if let name = entry.shiftName {
                Text(name).font(.title.bold())
                Text(entry.alarmText ?? "").font(.caption).foregroundStyle(.orange)
            } else {
                Text("倒班日历").font(.headline)
                Text("打开 App 在「我的」里设置班次").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(.background, for: .widget)
    }
}

struct ShiftWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ShiftWidget", provider: ShiftProvider()) { entry in
            ShiftWidgetView(entry: entry)
        }
        .configurationDisplayName("倒班日历")
        .description("今天什么班、闹钟几点")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct PaibanLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<PaibanAlarmMetadata>.self) { context in
            HStack {
                Image(systemName: "alarm.fill").foregroundStyle(.orange)
                VStack(alignment: .leading) {
                    Text(context.attributes.metadata?.shiftLabel ?? "倒班闹钟").bold()
                    Text("闹钟").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding()
            .activityBackgroundTint(Color.black.opacity(0.6))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "alarm.fill").foregroundStyle(.orange)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.metadata?.shiftLabel ?? "倒班闹钟")
                }
            } compactLeading: {
                Image(systemName: "alarm.fill").foregroundStyle(.orange)
            } compactTrailing: {
                Text(context.attributes.metadata?.shiftLabel ?? "")
            } minimal: {
                Image(systemName: "alarm.fill").foregroundStyle(.orange)
            }
        }
    }
}

@main
struct PaibanWidgetBundle: WidgetBundle {
    var body: some Widget {
        ShiftWidget()
        PaibanLiveActivity()
    }
}
