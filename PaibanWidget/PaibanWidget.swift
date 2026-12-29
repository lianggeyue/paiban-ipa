import WidgetKit
import SwiftUI
import AlarmKit
import ActivityKit
import AppIntents

// 桌面小组件：整月倒班日历（大号）/ 两周（中号）/ 今日班次（小号）。
// 数据来源优先级：
// 1. App Groups（多组并存：免费组 + 证书组1~5，任一可用）里的默认倒班方案；
// 2. 钥匙串共同访问组里的默认方案（免费 ID 签名时第二通道）；
// 3. 都读不到时，用长按「编辑小组件」里手填的周期班次 + 周期起点推算；
// 4. 都没有才显示引导。

struct ShiftWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "倒班日历设置"
    static var description = IntentDescription("应用里已设置默认方案且签名带 App Groups 时可留空；读不到时在这里填周期班次和起点。")

    @Parameter(title: "周期班次",
               description: "填班次顺序，不要填方案名。如「中中中早早早夜夜夜休休休」，或逗号分隔全名「中班,中班,中班,早班,早班,早班,夜班,夜班,夜班,休班,休班,休班」")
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
    /// 已知班次词表，长词优先匹配（上夜班 先于 夜班）
    static let knownNames = ["上夜班", "下夜班", "长白班", "中班", "早班", "白班",
                             "夜班", "晚班", "休班", "休息", "上班", "下班"]

    /// 解析周期；解析不出有效序列返回 []（如误填方案名「二班」）
    static func parseNames(_ text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let separators = CharacterSet(charactersIn: ",，、;；/ \t\n")
        if trimmed.rangeOfCharacter(from: separators) != nil {
            let names = trimmed.components(separatedBy: separators)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .map { $0.count == 1 ? (shortNames[$0.first!] ?? $0) : $0 }
            // 至少 2 天才构成周期；自定义班次名用逗号分隔可正常使用
            return names.count >= 2 ? names : []
        }
        // 无分隔符：全名连写（中班中班…）或单字简写（中中中…）逐字扫描；
        // 出现无法识别的字（如方案名「二班」）判定为填错，返回空走引导
        var names: [String] = []
        var rest = Substring(trimmed)
        while let first = rest.first {
            if let known = knownNames.first(where: { rest.hasPrefix($0) }) {
                names.append(known)
                rest = rest.dropFirst(known.count)
            } else if let short = shortNames[first] {
                names.append(short)
                rest = rest.dropFirst()
            } else {
                return []
            }
        }
        return names.count >= 2 ? names : []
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

/// 小组件显示月份：存扩展自己的 UserDefaults，不依赖 App Groups。
/// 存目标年月（yyyy-MM）；无记录=显示本月，跨月自动跟随。
enum WidgetMonthStore {
    private static let key = "widgetDisplayMonth"
    static func monthStart(of date: Date) -> Date {
        let cal = Calendar.current
        return cal.date(from: cal.dateComponents([.year, .month], from: date)) ?? date
    }
    static func storedMonth() -> Date? {
        guard let s = UserDefaults.standard.string(forKey: key) else { return nil }
        let parts = s.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1]))
    }
    /// delta：-1 上月 / +1 下月（跨年自动进位）；0 回本月
    static func adjust(_ delta: Int) {
        let cal = Calendar.current
        if delta == 0 {
            UserDefaults.standard.removeObject(forKey: key)
            return
        }
        let base = storedMonth() ?? monthStart(of: Date())
        guard let target = cal.date(byAdding: .month, value: delta, to: base) else { return }
        if cal.isDate(target, equalTo: monthStart(of: Date()), toGranularity: .month) {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            let c = cal.dateComponents([.year, .month], from: target)
            UserDefaults.standard.set(String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0),
                                      forKey: key)
        }
    }
}

/// 小组件标题行 ‹ › 今 按钮（交互式小组件）
struct ChangeWidgetMonthIntent: AppIntent {
    static var title: LocalizedStringResource = "切换小组件月份"
    @Parameter(title: "月份偏移") var delta: Int
    init() { delta = 0 }
    init(delta: Int) { self.delta = delta }
    func perform() async throws -> some IntentResult {
        WidgetMonthStore.adjust(delta)
        WidgetCenter.shared.reloadTimelines(ofKind: "ShiftWidget")
        return .result()
    }
}

struct ShiftEntry: TimelineEntry {
    let date: Date
    let config: ShiftConfig?
    /// true=配置来自手填参数（无闹钟信息，小号不显示闹钟行）
    var manual: Bool = false
    /// 手填了周期班次但解析不出有效序列（如误填方案名），显示纠正引导
    var invalidManual: Bool = false
    /// 大/中号当前显示的月份（该月 1 日）
    var displayMonth: Date = Date()
}

struct ShiftProvider: AppIntentTimelineProvider {
    typealias Intent = ShiftWidgetIntent
    typealias Entry = ShiftEntry

    private func resolve(_ configuration: ShiftWidgetIntent) -> (ShiftConfig?, Bool, Bool) {
        if let config = SharedStore.defaultConfig(), config.isConfigured {
            return (config, false, false)
        }
        if let config = ManualCycle.config(cycleText: configuration.cycleText,
                                           anchorDate: configuration.anchorDate) {
            return (config, true, false)
        }
        let filled = !(configuration.cycleText?
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        return (nil, false, filled)
    }

    private func entry(date: Date, configuration: ShiftWidgetIntent) -> ShiftEntry {
        let (config, manual, invalid) = resolve(configuration)
        return ShiftEntry(date: date, config: config, manual: manual,
                          invalidManual: invalid,
                          displayMonth: WidgetMonthStore.storedMonth()
                              ?? WidgetMonthStore.monthStart(of: date))
    }

    func placeholder(in context: Context) -> ShiftEntry {
        ShiftEntry(date: Date(), config: SharedStore.defaultConfig(),
                   displayMonth: WidgetMonthStore.monthStart(of: Date()))
    }
    func snapshot(for configuration: ShiftWidgetIntent, in context: Context) async -> ShiftEntry {
        entry(date: Date(), configuration: configuration)
    }
    func timeline(for configuration: ShiftWidgetIntent, in context: Context) async -> Timeline<ShiftEntry> {
        let cal = Calendar.current
        // 每天零点刷新一条（未手动切换时跨月自动换月），排 14 天
        let entries = (0..<14).compactMap {
            cal.date(byAdding: .day, value: $0, to: cal.startOfDay(for: Date()))
        }.map { entry(date: $0, configuration: configuration) }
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
                case .accessoryInline: accessoryInline(config)
                case .accessoryCircular: accessoryCircular(config)
                case .accessoryRectangular: accessoryRectangular(config)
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

    // MARK: 锁屏小组件
    private func todayShift(_ config: ShiftConfig) -> (ShiftType?, DayMark?) {
        (ShiftEngine.shift(on: entry.date, config: config), config.mark(on: entry.date))
    }
    private func accessoryInline(_ config: ShiftConfig) -> some View {
        let (shift, mark) = todayShift(config)
        let holiday = ChinaHoliday.info(on: entry.date)
        var text = "今天 \(shift?.name ?? "无班次")"
        if let mark { text += " · \(mark.kind)" }
        else if let s = shift, s.alarmEnabled, !entry.manual { text += " · 闹钟 \(s.alarmText)" }
        if let name = holiday?.name { text += " · \(name)" }
        return Text(text)
    }
    private func accessoryCircular(_ config: ShiftConfig) -> some View {
        let (shift, mark) = todayShift(config)
        return ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Text(String((shift?.name ?? "无").prefix(2)))
                    .font(.system(size: 15, weight: .bold)).lineLimit(1)
                Text(circularSub(shift: shift, mark: mark))
                    .font(.system(size: 9)).lineLimit(1)
            }
        }
    }
    private func circularSub(shift: ShiftType?, mark: DayMark?) -> String {
        if let mark { return mark.kind }
        if let shift, shift.alarmEnabled, !entry.manual { return shift.alarmText }
        return ""
    }
    private func accessoryRectangular(_ config: ShiftConfig) -> some View {
        let (shift, mark) = todayShift(config)
        let holiday = ChinaHoliday.info(on: entry.date)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: entry.date)
        let ts = tomorrow.flatMap { ShiftEngine.shift(on: $0, config: config) }
        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Image(systemName: "calendar")
                Text(shift?.name ?? "无班次").font(.headline).lineLimit(1)
                if let mark { Text(mark.kind).font(.caption.bold()) }
                if let name = holiday?.name { Text(name).font(.caption) }
                else if holiday?.isRest == true { Text("休").font(.caption) }
                else if holiday?.isWorkday == true { Text("调休上班").font(.caption) }
            }
            if let s = shift, !entry.manual {
                Text(mark?.silenceAlarm == true ? "闹钟不响"
                     : (s.alarmEnabled
                        ? "闹钟 \(s.dayOffset == 0 ? "" : s.dayOffsetText + " ")\(s.alarmText)"
                        : "不响闹钟"))
                    .font(.caption)
            }
            if let ts { Text("明天 \(ts.name)").font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var guideView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("倒班日历").font(.headline)
            if entry.invalidManual {
                Text("周期班次请填班次顺序，如「中中中早早早夜夜夜休休休」，不要填方案名。")
                    .font(.caption).foregroundStyle(.red)
                Text("长按小组件 →「编辑小组件」修改周期班次，周期起点填周期第 1 天日期。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("长按小组件 →「编辑小组件」，填周期班次和周期起点，这里会显示整月排班。")
                    .font(.caption).foregroundStyle(.secondary)
                if family != .systemSmall {
                    Text("周期班次如「中中中早早早夜夜夜休休休」，不要填方案名；起点填周期第 1 天日期。也可在应用「我的」里设置默认方案，签名保留扩展时小组件可免设置直接显示（同步状态在「我的」页底部可看）。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// 标题行年月切换：‹ 年月 › 今
    private func monthSwitcher(font: Font) -> some View {
        HStack(spacing: 6) {
            Button(intent: ChangeWidgetMonthIntent(delta: -1)) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(Color.secondary.opacity(0.12)).clipShape(Circle())
            }
            .buttonStyle(.plain)
            Text(ChineseDate.yearMonth(entry.displayMonth)).font(font)
                .lineLimit(1).minimumScaleFactor(0.7)
                .fixedSize(horizontal: true, vertical: false)
            Button(intent: ChangeWidgetMonthIntent(delta: 1)) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(Color.secondary.opacity(0.12)).clipShape(Circle())
            }
            .buttonStyle(.plain)
            Button(intent: ChangeWidgetMonthIntent(delta: 0)) {
                Text("今").font(.system(size: 12, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(Color.secondary.opacity(0.12)).clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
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
            if let mark = config.mark(on: today) {
                Text(mark.note.isEmpty ? mark.kind : "\(mark.kind)：\(mark.note)")
                    .font(.caption.bold()).foregroundStyle(.purple).lineLimit(1)
            }
            if let s = shift, !entry.manual {
                Text(config.mark(on: today)?.silenceAlarm == true ? "闹钟不响" : (s.alarmEnabled
                     ? "闹钟 \(s.dayOffset == 0 ? "" : s.dayOffsetText + " ")\(s.alarmText)"
                     : "不响闹钟"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let ts = tomorrowShift {
                Text("明天 \(ts.name)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: 中号：本月显示本周+下周，切换到其他月份显示该月头两周
    private func mediumView(_ config: ShiftConfig) -> some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: entry.date)
        let isCurrentMonth = cal.isDate(entry.displayMonth, equalTo: today,
                                        toGranularity: .month)
        let base = isCurrentMonth ? today : entry.displayMonth
        let weekday = cal.component(.weekday, from: base)
        let weekStart = cal.date(byAdding: .day, value: -(weekday - 1), to: base) ?? base
        let days = (0..<14).compactMap { cal.date(byAdding: .day, value: $0, to: weekStart) }
        return VStack(spacing: 4) {
            HStack {
                monthSwitcher(font: .subheadline.bold())
                Spacer()
            }
            weekdayRow(fontSize: 10)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7),
                      spacing: 3) {
                ForEach(days, id: \.self) { day in
                    dayCell(day, config: config, compact: true,
                            inMonth: cal.isDate(day, equalTo: entry.displayMonth,
                                                toGranularity: .month))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: 大号：整月日历（标题行 ‹ › 切换年月，「今」回本月）
    private func largeView(_ config: ShiftConfig) -> some View {
        let cal = Calendar.current
        let first = entry.displayMonth
        let weekday = cal.component(.weekday, from: first)
        let start = cal.date(byAdding: .day, value: -(weekday - 1), to: first) ?? first
        let days = (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
        return VStack(spacing: 3) {
            HStack {
                monthSwitcher(font: .headline)
                Spacer()
            }
            weekdayRow(fontSize: 11)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7),
                      spacing: 2) {
                ForEach(days, id: \.self) { day in
                    dayCell(day, config: config, compact: false,
                            inMonth: cal.isDate(day, equalTo: entry.displayMonth,
                                                toGranularity: .month))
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
        // 今天高亮只在显示本月时出现（切到其他月份不圈今天）
        let isToday = cal.isDate(day, inSameDayAs: entry.date)
            && cal.isDate(entry.displayMonth, equalTo: entry.date, toGranularity: .month)
        let shift = ShiftEngine.shift(on: day, config: config)
        let holiday = ChinaHoliday.info(on: day)
        let mark = config.mark(on: day)
        return VStack(spacing: 1) {
            Text("\(cal.component(.day, from: day))")
                .font(.system(size: compact ? 12 : 14,
                              weight: isToday ? .bold : .regular))
                .foregroundStyle(isToday ? Color.white : (holiday?.isRest == true ? Color.red : Color.primary))
                .frame(width: compact ? 20 : 24, height: compact ? 20 : 24)
                .background(isToday ? widgetBlue : Color.clear)
                .clipShape(Circle())
            if !compact {
                Text(holiday?.name ?? ChineseDate.lunar(day))
                    .font(.system(size: 8))
                    .foregroundStyle(holiday?.name != nil ? Color.red : Color.secondary).lineLimit(1)
            }
            HStack(spacing: 1) {
            if holiday?.isRest == true || holiday?.isWorkday == true {
                Text(holiday?.isRest == true ? "休" : "班")
                    .font(.system(size: 8, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 2)
                    .background(holiday?.isRest == true ? Color.red.opacity(0.8) : Color.orange)
                    .clipShape(Capsule())
            }
            if let mark {
                Text(mark.shortText)
                    .font(.system(size: 8, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 12, height: 12)
                    .background(Color.purple).clipShape(Circle())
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
        .description("整月排班日历与锁屏今日班次，今天什么班一目了然")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

struct PaibanLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<PaibanAlarmMetadata>.self) { context in
            HStack {
                Image(systemName: "alarm.fill").foregroundStyle(.orange)
                VStack(alignment: .leading) {
                    Text("\(context.attributes.metadata?.shiftLabel ?? "倒班")起床闹钟").bold()
                    switch context.state.mode {
                    case .countdown:
                        Text("稍后提醒倒计时中").font(.caption).foregroundStyle(.secondary)
                    case .paused:
                        Text("已暂停").font(.caption).foregroundStyle(.secondary)
                    case .alert:
                        Text("到时间了，该起床上班了").font(.caption).foregroundStyle(.secondary)
                    @unknown default:
                        Text("倒班闹钟").font(.caption).foregroundStyle(.secondary)
                    }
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
