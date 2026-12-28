import SwiftUI

// MARK: - 班次配色（中=橙、白=蓝、夜=靛、休=绿）

extension ShiftKind {
    var color: Color {
        switch self {
        case .zhong: return .orange
        case .bai: return .blue
        case .ye: return .indigo
        case .xiu: return .green
        }
    }
    var gradient: LinearGradient {
        LinearGradient(colors: [color.opacity(0.85), color],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    var symbol: String {
        switch self {
        case .zhong: return "sun.max.fill"
        case .bai: return "sunrise.fill"
        case .ye: return "moon.stars.fill"
        case .xiu: return "leaf.fill"
        }
    }
}

/// 顶栏蓝（约 #00A0E9）
private let brandBlue = Color(red: 0.0, green: 160.0 / 255.0, blue: 233.0 / 255.0)

struct ContentView: View {
    @StateObject private var scheduler = AlarmScheduler()
    @AppStorage("anchorTime") private var anchorTime: Double = ShiftEngine.defaultAnchor.timeIntervalSince1970
    @State private var wakeZhong = Date()
    @State private var wakeBai = Date()
    @State private var wakeYe = Date()
    @AppStorage("wakeZhongEnabled") private var zhongEnabled = true
    @AppStorage("wakeBaiEnabled") private var baiEnabled = true
    @AppStorage("wakeYeEnabled") private var yeEnabled = true
    @State private var displayedMonth: Date = ContentView.startOfMonth(Date())
    @State private var selectedDate: Date = Calendar.current.startOfDay(for: Date())

    private var anchor: Date { Date(timeIntervalSince1970: anchorTime) }

    private static func startOfMonth(_ date: Date) -> Date {
        let cal = Calendar.current
        return cal.date(from: cal.dateComponents([.year, .month], from: date)) ?? date
    }

    var body: some View {
        TabView {
            page(title: "首页") { homePage }
                .tabItem { Label("首页", systemImage: "house.fill") }
            page(title: "倒班日历") { calendarPage }
                .tabItem { Label("倒班日历", systemImage: "calendar") }
            alarmPage
                .tabItem { Label("倒班闹钟", systemImage: "alarm.fill") }
            page(title: "我的") { profilePage }
                .tabItem { Label("我的", systemImage: "person.fill") }
        }
        .tint(brandBlue)
        .onAppear { loadWakeTimes() }
    }

    /// 蓝色顶栏 + 白字标题的页面外壳
    private func page<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) { content() }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(brandBlue, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }

    // MARK: - 首页

    private var homePage: some View {
        Group {
            todayCard
            upcomingCard
        }
    }

    private var todayCard: some View {
        let today = Date()
        let shift = ShiftEngine.shift(on: today, anchor: anchor)
        let blockDay = ShiftEngine.dayIndexInBlock(on: today, anchor: anchor)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(dateText(today, format: "M月d日 EEEE") + " · " + lunarText(today))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.85))
                    Text("\(shift.label) · 第\(blockDay)天")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
                Spacer()
                Image(systemName: shift.symbol)
                    .font(.system(size: 40))
                    .foregroundStyle(.white.opacity(0.9))
            }
            HStack(spacing: 8) {
                Image(systemName: shift == .xiu || !isEnabled(shift) ? "bell.slash.fill" : "alarm.fill")
                Text(alarmSummary(shift, prefix: "今天"))
                    .font(.headline)
                Spacer()
                Text("明天 \(ShiftEngine.shift(on: tomorrow, anchor: anchor).label)")
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.25), in: Capsule())
            }
            .foregroundStyle(.white)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shift.gradient, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: shift.color.opacity(0.35), radius: 12, x: 0, y: 6)
    }

    private var tomorrow: Date {
        Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
    }

    private var upcomingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("未来7天").font(.headline)
            ForEach(0..<7, id: \.self) { offset in
                let day = Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()
                let shift = ShiftEngine.shift(on: day, anchor: anchor)
                HStack(spacing: 10) {
                    Text(offset == 0 ? "今天" : dateText(day, format: "M/d EEE"))
                        .font(.subheadline.weight(offset == 0 ? .bold : .regular))
                        .frame(width: 86, alignment: .leading)
                    Text(shift.rawValue)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(shift.color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    Text("\(shift.label)第\(ShiftEngine.dayIndexInBlock(on: day, anchor: anchor))天")
                        .font(.subheadline)
                    Spacer()
                    Text(shift == .xiu ? "不响" : (isEnabled(shift) ? wakeText(shift) : "已关"))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if offset < 6 { Divider() }
            }
            legend
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var legend: some View {
        HStack(spacing: 14) {
            ForEach(ShiftKind.allCases, id: \.self) { shift in
                HStack(spacing: 4) {
                    Circle().fill(shift.color).frame(width: 8, height: 8)
                    Text(shift.label).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text("中3白3夜3休3").font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: - 倒班日历

    private var calendarPage: some View {
        VStack(spacing: 12) {
            monthCalendar
            selectedDetail
        }
    }

    private var monthCalendar: some View {
        VStack(spacing: 0) {
            // 蓝条：年月 + 左右翻月
            HStack {
                Button { moveMonth(-1) } label: {
                    Image(systemName: "chevron.left")
                        .font(.headline.weight(.bold))
                        .frame(width: 44, height: 40)
                }
                Spacer()
                Text(dateText(displayedMonth, format: "yyyy年M月"))
                    .font(.title3.bold())
                Spacer()
                Button { moveMonth(1) } label: {
                    Image(systemName: "chevron.right")
                        .font(.headline.weight(.bold))
                        .frame(width: 44, height: 40)
                }
            }
            .foregroundStyle(.white)
            .background(brandBlue)
            .buttonStyle(.plain)

            // 星期行（周日起始）
            HStack(spacing: 0) {
                ForEach(Array(["日", "一", "二", "三", "四", "五", "六"].enumerated()), id: \.offset) { index, name in
                    Text(name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(index == 0 || index == 6 ? Color.red : .primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
            }
            .background(Color(.secondarySystemGroupedBackground))

            // 月历格子：6 行 × 7 列，含上下月补位
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
                ForEach(gridDays, id: \.self) { day in
                    dayCell(day)
                }
            }
            .background(Color(.secondarySystemGroupedBackground))

            if !isCurrentMonth {
                Button("回到本月") {
                    withAnimation {
                        displayedMonth = Self.startOfMonth(Date())
                        selectedDate = Calendar.current.startOfDay(for: Date())
                    }
                }
                .font(.subheadline.weight(.medium))
                .padding(.vertical, 10)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
    }

    private var isCurrentMonth: Bool {
        Calendar.current.isDate(displayedMonth, equalTo: Date(), toGranularity: .month)
    }

    private func moveMonth(_ delta: Int) {
        withAnimation {
            displayedMonth = Calendar.current.date(byAdding: .month, value: delta, to: displayedMonth) ?? displayedMonth
        }
    }

    /// 从本月 1 号所在周的周日开始，共 42 天。
    private var gridDays: [Date] {
        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: displayedMonth) // 周日=1
        guard let start = cal.date(byAdding: .day, value: -(weekday - 1), to: displayedMonth) else { return [] }
        return (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    private func dayCell(_ day: Date) -> some View {
        let cal = Calendar.current
        let shift = ShiftEngine.shift(on: day, anchor: anchor)
        let inMonth = cal.isDate(day, equalTo: displayedMonth, toGranularity: .month)
        let isToday = cal.isDateInToday(day)
        let isSelected = cal.isDate(day, inSameDayAs: selectedDate)
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) { selectedDate = cal.startOfDay(for: day) }
        } label: {
            VStack(spacing: 1) {
                Text("\(cal.component(.day, from: day))")
                    .font(.system(size: 19, weight: isToday ? .bold : .medium, design: .rounded))
                    .foregroundStyle(inMonth ? (isToday ? brandBlue : .primary) : .secondary.opacity(0.6))
                Text(lunarText(day))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary.opacity(inMonth ? 1 : 0.6))
                Text(shift.label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(shift.color.opacity(inMonth ? 1 : 0.45))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 66)
            .background(isToday ? brandBlue.opacity(0.14) : Color.clear)
            .overlay {
                Rectangle()
                    .strokeBorder(isSelected ? brandBlue : Color.gray.opacity(0.18),
                                  lineWidth: isSelected ? 2 : 0.5)
            }
        }
        .buttonStyle(.plain)
    }

    private var selectedDetail: some View {
        let shift = ShiftEngine.shift(on: selectedDate, anchor: anchor)
        let blockDay = ShiftEngine.dayIndexInBlock(on: selectedDate, anchor: anchor)
        let isToday = Calendar.current.isDateInToday(selectedDate)
        return HStack(spacing: 12) {
            Image(systemName: shift.symbol)
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(shift.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(dateText(selectedDate, format: "M月d日 EEEE")) · \(lunarText(selectedDate))\(isToday ? "（今天）" : "")")
                    .font(.headline)
                Text("\(shift.label)第\(blockDay)天 · \(alarmSummary(shift, prefix: ""))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - 倒班闹钟

    private var alarmPage: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("班次闹钟").font(.headline).padding(.bottom, 4)
                        alarmRow(.zhong, selection: $wakeZhong, enabled: $zhongEnabled)
                        Divider()
                        alarmRow(.bai, selection: $wakeBai, enabled: $baiEnabled)
                        Divider()
                        alarmRow(.ye, selection: $wakeYe, enabled: $yeEnabled)
                        Divider()
                        HStack(spacing: 10) {
                            Image(systemName: ShiftKind.xiu.symbol).foregroundStyle(ShiftKind.xiu.color)
                            Text("休班").font(.body)
                            Spacer()
                            Text("不响闹钟").foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 8)
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    VStack(alignment: .leading, spacing: 12) {
                        Button {
                            Task { await apply() }
                        } label: {
                            HStack {
                                Image(systemName: "alarm.fill")
                                Text("一键按排班排未来36天真闹钟").font(.headline)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(brandBlue, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        Text(scheduler.status).font(.footnote.weight(.medium))
                        Text("真闹钟走系统 AlarmKit：静音、勿扰也能响，App 关了也响。改了时间、开关或起点后，点上面按钮重新排。至少每36天打开一次 App 续排。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("倒班闹钟")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(brandBlue, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await apply() }
                    } label: {
                        Image(systemName: "plus")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel("按排班排闹钟")
                }
            }
        }
        .onChange(of: wakeZhong) { _, new in save("wakeZhong", new) }
        .onChange(of: wakeBai) { _, new in save("wakeBai", new) }
        .onChange(of: wakeYe) { _, new in save("wakeYe", new) }
    }

    private func alarmRow(_ shift: ShiftKind, selection: Binding<Date>, enabled: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: shift.symbol).foregroundStyle(shift.color)
            Text(shift.label).font(.body)
            Spacer()
            DatePicker("", selection: selection, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .disabled(!enabled.wrappedValue)
                .opacity(enabled.wrappedValue ? 1 : 0.4)
            Toggle("", isOn: enabled)
                .labelsHidden()
                .tint(brandBlue)
        }
        .padding(.vertical, 4)
    }

    // MARK: - 我的

    private var profilePage: some View {
        Group {
            VStack(alignment: .leading, spacing: 6) {
                Text("排班设置").font(.headline).padding(.bottom, 4)
                DatePicker(selection: Binding(
                    get: { anchor },
                    set: { anchorTime = $0.timeIntervalSince1970 }),
                    displayedComponents: .date) {
                    HStack(spacing: 10) {
                        Image(systemName: "calendar").foregroundStyle(brandBlue)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("排班起点").font(.body)
                            Text("中班第1天").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Divider()
                HStack(spacing: 10) {
                    Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(brandBlue)
                    Text("排班周期").font(.body)
                    Spacer()
                    Text("中3 · 白3 · 夜3 · 休3").foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
                legend.padding(.top, 4)
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(alignment: .leading, spacing: 8) {
                Text("说明").font(.headline)
                Text("改了排班起点后，去「倒班闹钟」页点一键排闹钟，未来36天的真闹钟会按新排班重排。")
                Text("真闹钟走系统 AlarmKit，静音和勿扰模式下也能响，App 关了也响；至少每36天打开一次 App 续排。")
                Text("小组件显示今天的班次和闹钟时间，排班按预置周期计算。")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    // MARK: - 工具（存储键与旧版一致）

    private func isEnabled(_ shift: ShiftKind) -> Bool {
        switch shift {
        case .zhong: return zhongEnabled
        case .bai: return baiEnabled
        case .ye: return yeEnabled
        case .xiu: return false
        }
    }

    private func alarmSummary(_ shift: ShiftKind, prefix: String) -> String {
        if shift == .xiu { return prefix.isEmpty ? "不响闹钟" : "\(prefix)休息，不响闹钟" }
        if !isEnabled(shift) { return "\(shift.label)闹钟已关" }
        return "起床闹钟 \(wakeText(shift))"
    }

    private func dateText(_ date: Date, format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = format
        return f.string(from: date)
    }

    /// 农历小字：初一显示农历月名，其余显示农历日。
    private func lunarText(_ date: Date) -> String {
        let cal = Calendar(identifier: .chinese)
        let month = cal.component(.month, from: date)
        let day = cal.component(.day, from: date)
        if day == 1 {
            let months = ["正月", "二月", "三月", "四月", "五月", "六月",
                          "七月", "八月", "九月", "十月", "冬月", "腊月"]
            return months.indices.contains(month - 1) ? months[month - 1] : "初一"
        }
        let days = ["初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十",
                    "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十",
                    "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十"]
        return days.indices.contains(day - 1) ? days[day - 1] : ""
    }

    private func wakeText(_ shift: ShiftKind) -> String {
        switch shift {
        case .zhong: return timeText(wakeZhong)
        case .bai: return timeText(wakeBai)
        case .ye: return timeText(wakeYe)
        case .xiu: return "不响"
        }
    }
    private func timeText(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f.string(from: d)
    }
    private func loadWakeTimes() {
        wakeZhong = stored("wakeZhong", fallback: (15, 0))
        wakeBai = stored("wakeBai", fallback: (6, 40))
        wakeYe = stored("wakeYe", fallback: (23, 0))
    }
    private func stored(_ key: String, fallback hm: (Int, Int)) -> Date {
        let mins = UserDefaults.standard.object(forKey: key) as? Int ?? (hm.0 * 60 + hm.1)
        return Calendar.current.date(bySettingHour: mins / 60, minute: mins % 60, second: 0, of: Date()) ?? Date()
    }
    private func save(_ key: String, _ d: Date) {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        UserDefaults.standard.set((c.hour ?? 0) * 60 + (c.minute ?? 0), forKey: key)
    }
    private func hm(_ d: Date) -> (Int, Int) {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0, c.minute ?? 0)
    }
    private func apply() async {
        save("wakeZhong", wakeZhong); save("wakeBai", wakeBai); save("wakeYe", wakeYe)
        await scheduler.reschedule(anchor: anchor, wakeTimes: [
            .zhong: zhongEnabled ? hm(wakeZhong) : nil,
            .bai: baiEnabled ? hm(wakeBai) : nil,
            .ye: yeEnabled ? hm(wakeYe) : nil,
            .xiu: nil
        ])
    }
}
