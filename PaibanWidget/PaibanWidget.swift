import WidgetKit
import SwiftUI
import AlarmKit
import ActivityKit

// 桌面小组件：整月倒班日历（大号）/ 两周（中号）/ 今日班次（小号）。
// 数据经 App Groups（group.com.wangpeng.paiban）共享默认方案；
// 签名证书不含 App Group 时读不到，显示引导（见 README 签名说明）。

struct ShiftEntry: TimelineEntry {
    let date: Date
    let config: ShiftConfig?
}

struct ShiftProvider: TimelineProvider {
    func placeholder(in context: Context) -> ShiftEntry {
        ShiftEntry(date: Date(), config: SharedStore.defaultConfig())
    }
    func getSnapshot(in context: Context, completion: @escaping (ShiftEntry) -> Void) {
        completion(ShiftEntry(date: Date(), config: SharedStore.defaultConfig()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ShiftEntry>) -> Void) {
        let cal = Calendar.current
        let config = SharedStore.defaultConfig()
        // 每天零点刷新一条（跨月自动换月），排 14 天
        let entries = (0..<14).compactMap {
            cal.date(byAdding: .day, value: $0, to: cal.startOfDay(for: Date()))
        }.map { ShiftEntry(date: $0, config: config) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

private let widgetBlue = Color(red: 0, green: 0.55, blue: 0.85)

struct ShiftWidgetView: View {
    var entry: ShiftEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let config = entry.config, config.isConfigured {
                switch family {
                case .systemSmall: smallView(config)
                case .systemMedium: mediumView(config)
                default: largeView(config)
                }
            } else {
                guideView
            }
        }
        .containerBackground(Color(.systemBackground), for: .widget)
    }

    private var guideView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("倒班日历").font(.headline)
            Text("打开应用在「我的」里设置倒班方案，这里会显示整月排班。")
                .font(.caption).foregroundStyle(.secondary)
            if family != .systemSmall {
                Text("已设置仍不显示：签名时请保留小组件扩展并开启 App Groups（group.com.wangpeng.paiban），再打开一次应用。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: 小号：今日班次
    private func smallView(_ config: ShiftConfig) -> some View {
        let today = entry.date
        let shift = ShiftEngine.shift(on: today, config: config)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today)
        let tomorrowShift = tomorrow.flatMap { ShiftEngine.shift(on: $0, config: config) }
        return VStack(alignment: .leading, spacing: 4) {
            Text(ChineseDate.monthDayWeekday(today))
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Circle().fill(shift?.color ?? .gray).frame(width: 10, height: 10)
                Text(shift?.name ?? "无班次").font(.title.bold()).lineLimit(1)
            }
            if let s = shift {
                Text(s.alarmEnabled
                     ? "闹钟 \(s.dayOffset == 0 ? "" : s.dayOffsetText + " ")\(s.alarmText)"
                     : "不响闹钟")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let ts = tomorrowShift {
                Text("明天 \(ts.name)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: 中号：本周 + 下周
    private func mediumView(_ config: ShiftConfig) -> some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: entry.date)
        let weekday = cal.component(.weekday, from: today)
        let weekStart = cal.date(byAdding: .day, value: -(weekday - 1), to: today) ?? today
        let days = (0..<14).compactMap { cal.date(byAdding: .day, value: $0, to: weekStart) }
        let shift = ShiftEngine.shift(on: today, config: config)
        return VStack(spacing: 4) {
            HStack {
                Text(ChineseDate.yearMonth(today)).font(.subheadline.bold())
                Spacer()
                if let s = shift {
                    HStack(spacing: 4) {
                        Circle().fill(s.color).frame(width: 8, height: 8)
                        Text("今天 \(s.name)").font(.caption.bold())
                    }
                }
            }
            weekdayRow(fontSize: 10)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7),
                      spacing: 3) {
                ForEach(days, id: \.self) { day in
                    dayCell(day, config: config, compact: true)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: 大号：整月日历
    private func largeView(_ config: ShiftConfig) -> some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: entry.date)
        let comps = cal.dateComponents([.year, .month], from: today)
        let first = cal.date(from: comps) ?? today
        let weekday = cal.component(.weekday, from: first)
        let start = cal.date(byAdding: .day, value: -(weekday - 1), to: first) ?? first
        let days = (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
        let curMonth = cal.component(.month, from: today)
        let shift = ShiftEngine.shift(on: today, config: config)
        return VStack(spacing: 3) {
            HStack {
                Text(ChineseDate.yearMonth(today)).font(.headline)
                Spacer()
                if let s = shift {
                    HStack(spacing: 4) {
                        Circle().fill(s.color).frame(width: 8, height: 8)
                        Text("今天 \(s.name)").font(.caption.bold())
                        if s.alarmEnabled {
                            Text(s.alarmText).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(s.color.opacity(0.14)).clipShape(Capsule())
                }
            }
            weekdayRow(fontSize: 11)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7),
                      spacing: 2) {
                ForEach(days, id: \.self) { day in
                    dayCell(day, config: config, compact: false,
                            inMonth: cal.component(.month, from: day) == curMonth)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func weekdayRow(fontSize: CGFloat) -> some View {
        HStack(spacing: 2) {
            ForEach(["日", "一", "二", "三", "四", "五", "六"], id: \.self) { d in
                Text(d).font(.system(size: fontSize, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(d == "日" || d == "六" ? .red.opacity(0.8) : .secondary)
            }
        }
    }

    private func dayCell(_ day: Date, config: ShiftConfig,
                         compact: Bool, inMonth: Bool = true) -> some View {
        let cal = Calendar.current
        let isToday = cal.isDate(day, inSameDayAs: entry.date)
        let shift = ShiftEngine.shift(on: day, config: config)
        return VStack(spacing: 1) {
            Text("\(cal.component(.day, from: day))")
                .font(.system(size: compact ? 12 : 14,
                              weight: isToday ? .bold : .regular))
                .foregroundStyle(isToday ? .white : .primary)
                .frame(width: compact ? 20 : 24, height: compact ? 20 : 24)
                .background(isToday ? widgetBlue : Color.clear)
                .clipShape(Circle())
            if !compact {
                Text(ChineseDate.lunar(day))
                    .font(.system(size: 8)).foregroundStyle(.secondary).lineLimit(1)
            }
            if let s = shift {
                Text(s.name)
                    .font(.system(size: compact ? 9 : 10, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(s.color)
                    .padding(.horizontal, 3).padding(.vertical, 1)
                    .background(s.color.opacity(0.14))
                    .clipShape(Capsule())
            } else {
                Text(" ").font(.system(size: compact ? 9 : 10))
            }
        }
        .frame(maxWidth: .infinity)
        .opacity(inMonth ? 1 : 0.35)
    }
}

struct ShiftWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ShiftWidget", provider: ShiftProvider()) { entry in
            ShiftWidgetView(entry: entry)
        }
        .configurationDisplayName("倒班日历")
        .description("整月排班日历，今天什么班一目了然")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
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
