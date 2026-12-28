import WidgetKit
import SwiftUI
import AlarmKit
import ActivityKit

// Home-screen widget: today's shift from the preset cycle
// (anchor 2026-12-26 = 中班 day 1). If the anchor is changed in the
// app, the widget keeps the preset until App Groups sharing is added.
struct ShiftEntry: TimelineEntry {
    let date: Date
    let shift: ShiftKind
    let blockDay: Int
}

struct ShiftProvider: TimelineProvider {
    func placeholder(in context: Context) -> ShiftEntry {
        ShiftEntry(date: Date(), shift: .zhong, blockDay: 1)
    }
    func getSnapshot(in context: Context, completion: @escaping (ShiftEntry) -> Void) {
        completion(entry(for: Date()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ShiftEntry>) -> Void) {
        let cal = Calendar.current
        var entries: [ShiftEntry] = []
        for offset in 0..<7 {
            if let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: Date())) {
                entries.append(entry(for: day))
            }
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
    private func entry(for date: Date) -> ShiftEntry {
        ShiftEntry(date: date,
                   shift: ShiftEngine.shift(on: date, anchor: ShiftEngine.defaultAnchor),
                   blockDay: ShiftEngine.dayIndexInBlock(on: date, anchor: ShiftEngine.defaultAnchor))
    }
}

struct ShiftWidgetView: View {
    var entry: ShiftEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.date, format: .dateTime.month().day().weekday(.abbreviated))
                .font(.caption).foregroundStyle(.secondary)
            Text(entry.shift.label).font(.title.bold())
            Text("第\(entry.blockDay)天").font(.caption)
            if let wake = entry.shift.defaultWake {
                Text(String(format: "闹钟 %02d:%02d", wake.0, wake.1)).font(.caption).foregroundStyle(.orange)
            } else {
                Text("不响").font(.caption).foregroundStyle(.secondary)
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

// Live Activity for AlarmKit countdown / paused states (required so the
// system keeps snoozed alarms).
struct PaibanLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<PaibanAlarmMetadata>.self) { context in
            HStack {
                Image(systemName: "alarm.fill").foregroundStyle(.orange)
                VStack(alignment: .leading) {
                    Text(context.attributes.metadata?.shiftLabel ?? "倒班日历").bold()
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
                    Text(context.attributes.metadata?.shiftLabel ?? "倒班日历")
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
