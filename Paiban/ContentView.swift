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

struct ContentView: View {
    @StateObject private var scheduler = AlarmScheduler()
    @AppStorage("anchorTime") private var anchorTime: Double = ShiftEngine.defaultAnchor.timeIntervalSince1970
    @State private var wakeZhong = Date()
    @State private var wakeBai = Date()
    @State private var wakeYe = Date()
    @State private var displayedMonth: Date = ContentView.startOfMonth(Date())
    @State private var selectedDate: Date = Calendar.current.startOfDay(for: Date())

    private var anchor: Date { Date(timeIntervalSince1970: anchorTime) }

    private static func startOfMonth(_ date: Date) -> Date {
        let cal = Calendar.current
        return cal.date(from: cal.dateComponents([.year, .month], from: date)) ?? date
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    todayCard
                    calendarCard
                    upcomingCard
                    alarmCard
                    settingsCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("排班日历")
            .onAppear { loadWakeTimes() }
        }
    }

    // MARK: 今日大卡片

    private var todayCard: some View {
        let today = Date()
        let shift = ShiftEngine.shift(on: today, anchor: anchor)
        let blockDay = ShiftEngine.dayIndexInBlock(on: today, anchor: anchor)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(dateText(today, format: "M月d日 EEEE"))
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
                Image(systemName: shift == .xiu ? "bell.slash.fill" : "alarm.fill")
                Text(shift == .xiu ? "今天休息，不响闹钟" : "起床闹钟 \(wakeText(shift))")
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

    // MARK: 排班日历（月视图）

    private var calendarCard: some View {
        VStack(spacing: 12) {
            HStack {
                Button { moveMonth(-1) } label: {
                    Image(systemName: "chevron.left")
                        .font(.headline)
                        .frame(width: 36, height: 36)
                        .background(Color(.tertiarySystemFill), in: Circle())
                }
                Spacer()
                VStack(spacing: 2) {
                    Text(dateText(displayedMonth, format: "yyyy年M月"))
                        .font(.title3.bold())
                    if !isCurrentMonth {
                        Button("回到本月") {
                            withAnimation {
                                displayedMonth = Self.startOfMonth(Date())
                                selectedDate = Calendar.current.startOfDay(for: Date())
                            }
                        }
                        .font(.caption.weight(.medium))
                    }
                }
                Spacer()
                Button { moveMonth(1) } label: {
                    Image(systemName: "chevron.right")
                        .font(.headline)
                        .frame(width: 36, height: 36)
                        .background(Color(.tertiarySystemFill), in: Circle())
                }
            }
            .buttonStyle(.plain)

            HStack(spacing: 0) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { name in
                    Text(name)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(Array(monthCells.enumerated()), id: \.offset) { _, cell in
                    if let day = cell {
                        dayCell(day)
                    } else {
                        Color.clear.frame(height: 54)
                    }
                }
            }

            Divider()
            selectedDetail
            legend
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var isCurrentMonth: Bool {
        Calendar.current.isDate(displayedMonth, equalTo: Date(), toGranularity: .month)
    }

    private func moveMonth(_ delta: Int) {
        withAnimation {
            displayedMonth = Calendar.current.date(byAdding: .month, value: delta, to: displayedMonth) ?? displayedMonth
        }
    }

    /// 本月格子：周一起始，前面补空位，末尾补齐整行。
    private var monthCells: [Date?] {
        let cal = Calendar.current
        guard let range = cal.range(of: .day, in: .month, for: displayedMonth) else { return [] }
        let weekday = cal.component(.weekday, from: displayedMonth) // 周日=1
        let leadingBlanks = (weekday + 5) % 7 // 周一=0
        var cells: [Date?] = Array(repeating: nil, count: leadingBlanks)
        for day in range {
            cells.append(cal.date(byAdding: .day, value: day - 1, to: displayedMonth))
        }
        while cells.count % 7 != 0 { cells.append(nil) }
        return cells
    }

    private func dayCell(_ day: Date) -> some View {
        let cal = Calendar.current
        let shift = ShiftEngine.shift(on: day, anchor: anchor)
        let isToday = cal.isDateInToday(day)
        let isSelected = cal.isDate(day, inSameDayAs: selectedDate)
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) { selectedDate = cal.startOfDay(for: day) }
        } label: {
            VStack(spacing: 3) {
                Text("\(cal.component(.day, from: day))")
                    .font(.callout.weight(isToday || isSelected ? .bold : .regular))
                    .foregroundStyle(isSelected ? .white : .primary)
                Text(shift.rawValue)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(isSelected ? .white : shift.color)
                    .frame(width: 20, height: 16)
                    .background(isSelected ? Color.white.opacity(0.3) : shift.color.opacity(0.16),
                                in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(isSelected ? shift.color : Color.clear,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                if isToday && !isSelected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(shift.color, lineWidth: 2)
                }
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
                Text("\(dateText(selectedDate, format: "M月d日 EEEE"))\(isToday ? "（今天）" : "")")
                    .font(.headline)
                Text("\(shift.label)第\(blockDay)天 · \(shift == .xiu ? "不响闹钟" : "闹钟 \(wakeText(shift))")")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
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

    // MARK: 未来几天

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
                    Text(shift == .xiu ? "不响" : wakeText(shift))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if offset < 6 { Divider() }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    // MARK: 闹钟

    private var alarmCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                Task { await apply() }
            } label: {
                HStack {
                    Image(systemName: "alarm.fill")
                    Text("按排班排未来36天真闹钟").font(.headline)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(LinearGradient(colors: [.orange, .pink],
                                           startPoint: .leading, endPoint: .trailing),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            Text(scheduler.status)
                .font(.footnote.weight(.medium))
            Text("真闹钟走系统 AlarmKit：静音、勿扰也能响，App 关了也响。改了时间或起点后，点上面按钮重新排。至少每36天打开一次 App 续排。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    // MARK: 设置

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("设置").font(.headline).padding(.bottom, 4)
            wakeRow(.zhong, selection: $wakeZhong)
            Divider()
            wakeRow(.bai, selection: $wakeBai)
            Divider()
            wakeRow(.ye, selection: $wakeYe)
            Divider()
            HStack(spacing: 10) {
                Image(systemName: ShiftKind.xiu.symbol).foregroundStyle(ShiftKind.xiu.color)
                Text("休班").font(.subheadline)
                Spacer()
                Text("不响闹钟").font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
            Divider()
            DatePicker(selection: Binding(
                get: { anchor },
                set: { anchorTime = $0.timeIntervalSince1970 }),
                displayedComponents: .date) {
                HStack(spacing: 10) {
                    Image(systemName: "calendar").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("排班起点").font(.subheadline)
                        Text("中班第1天").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onChange(of: wakeZhong) { _, new in save("wakeZhong", new) }
        .onChange(of: wakeBai) { _, new in save("wakeBai", new) }
        .onChange(of: wakeYe) { _, new in save("wakeYe", new) }
    }

    private func wakeRow(_ shift: ShiftKind, selection: Binding<Date>) -> some View {
        DatePicker(selection: selection, displayedComponents: .hourAndMinute) {
            HStack(spacing: 10) {
                Image(systemName: shift.symbol).foregroundStyle(shift.color)
                Text("\(shift.label)起床").font(.subheadline)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: 工具（存储键与旧版一致）

    private func dateText(_ date: Date, format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = format
        return f.string(from: date)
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
            .zhong: hm(wakeZhong), .bai: hm(wakeBai), .ye: hm(wakeYe), .xiu: nil
        ])
    }
}
