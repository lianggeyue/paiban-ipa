import WidgetKit
import SwiftUI
import AlarmKit
import ActivityKit
import AppIntents

// 桌面小组件：整月倒班日历（大号）/ 两周（中号）/ 今日班次（小号）。
// 数据来源优先级：
// 1. App Groups（group.com.wangpeng.paiban）里的默认倒班方案；
// 2. 读不到（签名证书不含 App Group）时，用长按「编辑小组件」里
//    手填的周期班次 + 周期起点推算，不依赖 App Groups；
// 3. 都没有才显示引导。

struct ShiftWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "倒班日历设置"
    static var description = IntentDescription("应用里已设置默认方案且签名带 App Groups 时可留空；读不到时在这里填周期班次和起点。")

    @Parameter(title: "周期班次",
               description: "按天顺序填一个周期，如「中班,中班,中班,早班,早班,早班,夜班,夜班,夜班,休班,休班,休班」，也可简写「中中中早早早夜夜夜休休休」")
    var cycleText: String?

    @Parameter(title: "周期起点",
               description: "周期第 1 天的日期；不填按今天为第 1 天")
    var anchorDate: Date?

    init() {}
}

/// 解析手填周期：逗号分隔全名 / 简写单字 / 全名连写都支持
enum ManualCycle {
    static let palette = ["#F2994A", "#2D9CDB", "#5B5BD6", "#27AE60", "#EB5757",
                          "#9B51E0", "#00A0E9", "#F2C94C", "#56CCF2", "#BB6BD9"]
    static let shortNames: [Character: String] = [
        "中": "中班", "早": "早班", "白": "白班", "夜": "夜班", "休": "休班",
    ]
    static let knownNames = ["中班", "早班", "白班", "夜班", "休班"]

    static func parseNames(_ text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let separators = CharacterSet(charactersIn: ",，、;；/ \t\n")
        if trimmed.rangeOfCharacter(from: separators) != nil {
            return trimmed.components(separatedBy: separators)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .map { $0.count == 1 ? (shortNames[$0.first!] ?? $0) : $0 }
        }
        // 无分隔符：全名连写（中班中班…）或单字简写（中中中…）逐字扫描
        var names: [String] = []
        var rest = Substring(trimmed)
        while let first = rest.first {
            if let known = knownNames.first(where: { rest.hasPrefix($0) }) {
                names.append(known)
                rest = rest.dropFirst(known.count)
            } else {
                names.append(shortNames[first] ?? String(first))
                rest = rest.dropFirst()
            }
        }
        return names
    }

    static func config(cycleText: String?, anchorDate: Date?) -> ShiftConfig? {
        guard let cycleText else { return nil }
        let names = Array(parseNames(cycleText).prefix(366))
        guard !names.isEmpty else { return nil }
        var shifts: [ShiftType] = []
        var cycle: [UUID] = []
        for name in names {
            if let existing = shifts.first(where: { $0.name == name }) {
                cycle.append(existing.id)
            } else {
                let s = ShiftType(name: name,
                                  colorHex: palette[shifts.count % palette.count],
                                  alarmEnabled: false)
                shifts.append(s)
                cycle.append(s.id)
            }
        }
        var config = ShiftConfig()
        config.shifts = shifts
        config.cycle = cycle
        config.anchorTime = Calendar.current
            .startOfDay(for: anchorDate ?? Date()).timeIntervalSince1970
        return config
    }
}

struct ShiftEntry: TimelineEntry {
    let date: Date
    let config: ShiftConfig?
    /// true=配置来自手填参数（无闹钟信息，小号不显示闹钟行）
    var manual: Bool = false
}

struct ShiftProvider: AppIntentTimelineProvider {
    typealias Intent = ShiftWidgetIntent
    typealias Entry = ShiftEntry

    private func resolve(_ configuration: ShiftWidgetIntent) -> (ShiftConfig?, Bool) {
        if let config = SharedStore.defaultConfig(), config.isConfigured {
            return (config, false)
        }
        if let config = ManualCycle.config(cycleText: configuration.cycleText,
                                           anchorDate: configuration.anchorDate) {
            return (config, true)
        }
        return (nil, false)
    }

    func placeholder(in context: Context) -> ShiftEntry {
        ShiftEntry(date: Date(), config: SharedStore.defaultConfig())
    }
    func snapshot(for configuration: ShiftWidgetIntent, in context: Context) async -> ShiftEntry {
        let (config, manual) = resolve(configuration)
        return ShiftEntry(date: Date(), config: config, manual: manual)
    }
    func timeline(for configuration: ShiftWidgetIntent, in context: Context) async -> Timeline<ShiftEntry> {
        let cal = Calendar.current
        let (config, manual) = resolve(configuration)
        // 每天零点刷新一条（跨月自动换月），排 14 天
        let entries = (0..<14).compactMap {
            cal.date(byAdding: .day, value: $0, to: cal.startOfDay(for: Date()))
        }.map { ShiftEntry(date: $0, config: config, manual: manual) }
        return Timeline(entries: entries, policy: .atEnd)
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
            Text("长按小组件 →「编辑小组件」，填周期班次和周期起点，这里会显示整月排班。")
                .font(.caption).foregroundStyle(.secondary)
            if family != .systemSmall {
                Text("周期班次如「中中中早早早夜夜夜休休休」，起点填周期第 1 天日期。也可在应用「我的」里设置默认方案（需签名带 App Groups）。")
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
            if let s = shift, !entry.manual {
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
        AppIntentConfiguration(kind: "ShiftWidget", intent: ShiftWidgetIntent.self,
                               provider: ShiftProvider()) { entry in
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
