import SwiftUI
import UniformTypeIdentifiers

private let brandBlue = Color(red: 0, green: 0.627, blue: 0.914) // #00A0E9

struct ContentView: View {
    @StateObject private var store = ShiftStore()
    @StateObject private var scheduler = AlarmScheduler()
    var body: some View {
        TabView {
            CalendarTab(store: store, scheduler: scheduler)
                .tabItem { Label("日历", systemImage: "calendar") }
            AlarmTab(store: store, scheduler: scheduler)
                .tabItem { Label("闹钟", systemImage: "alarm") }
            MineTab(store: store, scheduler: scheduler)
                .tabItem { Label("我的", systemImage: "person") }
        }
        .tint(brandBlue)
        .task {
            await scheduler.reschedule(config: store.config,
                                       alarmsOn: store.defaultPlan?.alarmsOn ?? true)
        }
    }
}

private func blueNav(_ title: String) -> some View {
    Text(title).font(.headline).foregroundStyle(.white)
}

private struct EmptyGuide: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "calendar.badge.plus").font(.system(size: 48)).foregroundStyle(.secondary)
            Text("还没有设置班次").font(.headline)
            Text("到「我的」里新建倒班方案，设置好周期和班次，日历和闹钟就会按你的排班显示。")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.padding(32)
    }
}


// MARK: - 24 小时制时间选择 + 响铃日期 + 铃声

/// 24 小时制时间按钮（HH:mm，点开滚轮选时/分，不出现 AM/PM）
struct TimeField24: View {
    @Binding var hour: Int
    @Binding var minute: Int
    var disabled: Bool = false
    var onChange: () -> Void = {}
    @State private var showPicker = false
    var body: some View {
        Button { showPicker = true } label: {
            Text(String(format: "%02d:%02d", hour, minute))
                .monospacedDigit()
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Color(.systemGray6)).cornerRadius(8)
        }
        .buttonStyle(.plain).disabled(disabled).opacity(disabled ? 0.4 : 1)
        .sheet(isPresented: $showPicker) {
            VStack(spacing: 8) {
                Text("选择时间（24小时制）").font(.headline).padding(.top)
                HStack(spacing: 0) {
                    Picker("时", selection: $hour) {
                        ForEach(0..<24, id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                    }.pickerStyle(.wheel).frame(maxWidth: .infinity)
                    Text(":").font(.title2)
                    Picker("分", selection: $minute) {
                        ForEach(0..<60, id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                    }.pickerStyle(.wheel).frame(maxWidth: .infinity)
                }
                Button("确定") { showPicker = false; onChange() }
                    .buttonStyle(.borderedProminent).tint(brandBlue).padding(.bottom)
            }
            .presentationDetents([.height(320)])
            .onChange(of: hour) { _, _ in onChange() }
            .onChange(of: minute) { _, _ in onChange() }
        }
    }
}

/// 一个班次的闹钟设置：时间(24h) + 响铃日期(当天/前一天/后一天) + 开关 + 铃声(内置/本地/试听)
struct ShiftAlarmControls: View {
    @Binding var hour: Int
    @Binding var minute: Int
    @Binding var enabled: Bool
    @Binding var dayOffset: Int
    @Binding var soundName: String?
    @Binding var soundLabel: String?
    var onChange: () -> Void = {}
    @ObservedObject private var preview = SoundPreview.shared
    @State private var showSoundPicker = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                TimeField24(hour: $hour, minute: $minute, disabled: !enabled, onChange: onChange)
                Menu {
                    Button("当天") { dayOffset = 0; onChange() }
                    Button("前一天") { dayOffset = -1; onChange() }
                    Button("后一天") { dayOffset = 1; onChange() }
                } label: {
                    HStack(spacing: 3) {
                        Text(offsetText)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color(.systemGray6)).cornerRadius(8)
                }.disabled(!enabled).opacity(enabled ? 1 : 0.4)
                Spacer()
                Toggle("", isOn: Binding(get: { enabled },
                                         set: { enabled = $0; onChange() })).labelsHidden()
            }
            HStack(spacing: 10) {
                Text("铃声").foregroundStyle(.secondary).font(.subheadline)
                Button { showSoundPicker = true } label: {
                    HStack(spacing: 3) {
                        Text(AlarmSounds.label(file: soundName, storedLabel: soundLabel))
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color(.systemGray6)).cornerRadius(8)
                }
                .buttonStyle(.plain)
                .disabled(!enabled).opacity(enabled ? 1 : 0.4)
                if soundName != nil {
                    Button {
                        preview.toggle(file: soundName)
                    } label: {
                        Image(systemName: preview.playingFile == soundName ? "stop.circle" : "play.circle")
                            .font(.title3).foregroundStyle(brandBlue)
                    }.buttonStyle(.plain)
                }
                Spacer()
            }
        }
        .sheet(isPresented: $showSoundPicker) {
            SoundPickerView(soundName: $soundName, soundLabel: $soundLabel,
                            onChange: onChange)
        }
    }
    private var offsetText: String {
        switch dayOffset { case -1: return "前一天"; case 1: return "后一天"; default: return "当天" }
    }
}

/// 铃声选取窗口：每行带试听按钮（播放/停止，切换自动停上一首），点行选中
struct SoundPickerView: View {
    @Binding var soundName: String?
    @Binding var soundLabel: String?
    var onChange: () -> Void = {}
    @ObservedObject private var preview = SoundPreview.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showImporter = false
    @State private var importError: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row(label: "系统默认", file: nil)
                }
                Section("内置铃声") {
                    ForEach(AlarmSounds.builtins) { b in
                        row(label: b.label, file: b.file)
                    }
                }
                Section("本地铃声") {
                    if let f = soundName,
                       !AlarmSounds.builtins.contains(where: { $0.file == f }) {
                        row(label: AlarmSounds.label(file: f, storedLabel: soundLabel),
                            file: f)
                    }
                    Button {
                        showImporter = true
                    } label: {
                        Label("选择本地铃声…", systemImage: "folder")
                    }
                    if let importError {
                        Text(importError).font(.caption).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("选择铃声")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .onDisappear { preview.stop() }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.audio]) { result in
            switch result {
            case .success(let url):
                Task {
                    if let (file, label) = await AlarmSounds.importLocalSound(from: url) {
                        soundName = file; soundLabel = label; importError = nil
                        onChange(); dismiss()
                    } else {
                        importError = "这个音频导入失败，换个文件试试（支持 mp3/m4a/wav 等）"
                    }
                }
            case .failure:
                importError = "没有选中文件"
            }
        }
    }

    private func row(label: String, file: String?) -> some View {
        HStack(spacing: 12) {
            Button {
                soundName = file
                soundLabel = file == nil ? nil : label
                onChange()
                dismiss()
            } label: {
                HStack(spacing: 8) {
                    Text(label).foregroundStyle(.primary)
                    if soundName == file {
                        Image(systemName: "checkmark").foregroundStyle(brandBlue).bold()
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let file {
                Button {
                    preview.toggle(file: file)
                } label: {
                    Image(systemName: preview.playingFile == file
                          ? "stop.circle.fill" : "play.circle")
                        .font(.title2).foregroundStyle(brandBlue)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(preview.playingFile == file ? "停止试听" : "试听\(label)")
            }
        }
    }
}

// MARK: - 日历

struct CalendarTab: View {
    @ObservedObject var store: ShiftStore
    @ObservedObject var scheduler: AlarmScheduler
    @State private var monthOffset = 0
    @State private var selected = Calendar.current.startOfDay(for: Date())
    @State private var noteDraft = ""
    @State private var showYearMonthPicker = false
    @State private var pickYear = Calendar.current.component(.year, from: Date())
    @State private var pickMonth = Calendar.current.component(.month, from: Date())

    private var monthDate: Date {
        Calendar.current.date(byAdding: .month, value: monthOffset,
                              to: Calendar.current.startOfDay(for: Date())) ?? Date()
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    todayCard
                    monthBar
                    weekdayRow
                    monthGrid
                    if store.config.isConfigured { detailCard } else { EmptyGuide() }
                }
            }
            .sheet(isPresented: $showYearMonthPicker) { yearMonthPicker }
            .navigationTitle("倒班日历")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(brandBlue, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }

    private var todayCard: some View {
        let today = Date()
        let shift = ShiftEngine.shift(on: today, config: store.config)
        return HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(ChineseDate.monthDayWeekday(today))
                    .font(.subheadline).opacity(0.9)
                Text(shift?.name ?? "未设置班次").font(.largeTitle.bold())
                if let s = shift {
                    let silenced = store.config.mark(on: today)?.silenceAlarm == true
                    Text(silenced ? "已标记请假，闹钟不响" : (s.alarmEnabled ? "闹钟 \(s.dayOffset == 0 ? "" : s.dayOffsetText + " ")\(s.alarmText)" : "不响闹钟")).font(.subheadline)
                }
                if let mark = store.config.mark(on: today) {
                    Text(mark.note.isEmpty ? mark.kind : "\(mark.kind)：\(mark.note)").font(.caption)
                }
            }
            Spacer()
            if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today),
               let ts = ShiftEngine.shift(on: tomorrow, config: store.config) {
                VStack { Text("明天").font(.caption); Text(ts.name).font(.headline) }
            }
        }
        .foregroundStyle(.white)
        .padding()
        .background(LinearGradient(colors: [shift?.color ?? brandBlue, (shift?.color ?? brandBlue).opacity(0.7)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private var monthBar: some View {
        HStack {
            Button { monthOffset -= 1 } label: { Image(systemName: "chevron.left") }
            Spacer()
            Button {
                let cal = Calendar.current
                let todayYear = cal.component(.year, from: Date())
                pickYear = min(max(cal.component(.year, from: monthDate), todayYear - 10), todayYear + 10)
                pickMonth = cal.component(.month, from: monthDate)
                showYearMonthPicker = true
            } label: {
                HStack(spacing: 4) {
                    Text(ChineseDate.yearMonth(monthDate)).font(.headline)
                    Image(systemName: "chevron.down").font(.caption.bold())
                }
            }
            .accessibilityLabel("选择年份和月份")
            Spacer()
            Button { monthOffset += 1 } label: { Image(systemName: "chevron.right") }
            if monthOffset != 0 {
                Button("今天") { monthOffset = 0; selected = Calendar.current.startOfDay(for: Date()) }
                    .font(.subheadline)
            }
        }
        .foregroundStyle(.white).padding(.horizontal).padding(.vertical, 10)
        .background(brandBlue)
    }

    private var yearMonthPicker: some View {
        let todayYear = Calendar.current.component(.year, from: Date())
        return NavigationStack {
            HStack(spacing: 0) {
                Picker("年份", selection: $pickYear) {
                    ForEach((todayYear - 10)...(todayYear + 10), id: \.self) { y in
                        Text("\(y)年").tag(y)
                    }
                }
                .pickerStyle(.wheel)
                Picker("月份", selection: $pickMonth) {
                    ForEach(1...12, id: \.self) { m in
                        Text("\(m)月").tag(m)
                    }
                }
                .pickerStyle(.wheel)
            }
            .navigationTitle("选择年月")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showYearMonthPicker = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") {
                        let cal = Calendar.current
                        let now = Date()
                        monthOffset = (pickYear - cal.component(.year, from: now)) * 12
                            + (pickMonth - cal.component(.month, from: now))
                        // 选中日跟到目标月（同号日期，超出当月天数则取月末）
                        let day = cal.component(.day, from: selected)
                        if let first = cal.date(from: DateComponents(year: pickYear, month: pickMonth, day: 1)),
                           let days = cal.range(of: .day, in: .month, for: first),
                           let target = cal.date(from: DateComponents(year: pickYear, month: pickMonth,
                                                                       day: min(day, days.count))) {
                            selected = cal.startOfDay(for: target)
                        }
                        showYearMonthPicker = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var weekdayRow: some View {
        HStack(spacing: 0) {
            ForEach(["日","一","二","三","四","五","六"], id: \.self) { d in
                Text(d).frame(maxWidth: .infinity).font(.caption)
                    .foregroundStyle(d == "日" || d == "六" ? .red : .secondary)
            }
        }.padding(.vertical, 6).background(Color(.systemGray6))
    }

    private var gridDays: [Date] {
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month], from: monthDate)
        guard let first = cal.date(from: comps) else { return [] }
        let weekday = cal.component(.weekday, from: first) // 1=周日
        guard let start = cal.date(byAdding: .day, value: -(weekday - 1), to: first) else { return [] }
        return (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    private var monthGrid: some View {
        let cal = Calendar.current
        let curMonth = cal.component(.month, from: monthDate)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
            ForEach(gridDays, id: \.self) { day in
                let inMonth = cal.component(.month, from: day) == curMonth
                let isToday = cal.isDateInToday(day)
                let isSel = cal.isDate(day, inSameDayAs: selected)
                let shift = ShiftEngine.shift(on: day, config: store.config)
                let holiday = ChinaHoliday.info(on: day)
                let mark = store.config.mark(on: day)
                VStack(spacing: 2) {
                    HStack(spacing: 2) {
                        Text("\(cal.component(.day, from: day))")
                            .font(.title3).fontWeight(isToday ? .bold : .regular)
                            .foregroundStyle(holiday?.isRest == true ? Color.red : Color.primary)
                        if holiday?.isRest == true {
                            Text("休").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 3).padding(.vertical, 1)
                                .background(Color.red.opacity(0.8)).clipShape(Capsule())
                        } else if holiday?.isWorkday == true {
                            Text("班").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 3).padding(.vertical, 1)
                                .background(Color.orange).clipShape(Capsule())
                        }
                    }
                    Text(holiday?.name ?? ChineseDate.lunar(day))
                        .font(.caption2).lineLimit(1)
                        .foregroundStyle(holiday?.name != nil ? Color.red : Color.secondary)
                    HStack(spacing: 2) {
                        Text(shift?.name ?? " ")
                            .font(.caption2).lineLimit(1)
                            .foregroundStyle(shift?.color ?? .secondary)
                        if let mark {
                            Text(mark.shortText).font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 14, height: 14)
                                .background(Color.purple).clipShape(Circle())
                        }
                    }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 6)
                .opacity(inMonth ? 1 : 0.35)
                .background(isToday ? brandBlue.opacity(0.15) : Color.clear)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(isSel ? brandBlue : Color(.systemGray5), lineWidth: isSel ? 2 : 0.5))
                .contentShape(Rectangle())
                .onTapGesture { selected = cal.startOfDay(for: day) }
            }
        }
    }

    private func autoReschedule() {
        Task { await scheduler.reschedule(config: store.config,
                                          alarmsOn: store.defaultPlan?.alarmsOn ?? true) }
    }

    private var detailCard: some View {
        let shift = ShiftEngine.shift(on: selected, config: store.config)
        let overridden = ShiftEngine.isOverride(on: selected, config: store.config)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(ChineseDate.full(selected)).font(.headline)
                Spacer()
                if overridden { Text("已手动改").font(.caption).foregroundStyle(.orange) }
            }
            HStack {
                Circle().fill(shift?.color ?? .gray).frame(width: 14, height: 14)
                Text(shift?.name ?? "无班次").font(.title3.bold())
                Spacer()
                if let s = shift { Text(s.alarmEnabled ? "闹钟 \(s.dayOffset == 0 ? "" : s.dayOffsetText + " ")\(s.alarmText)" : "不响").foregroundStyle(.secondary) }
            }
            Menu {
                ForEach(store.config.shifts) { s in
                    Button(s.name) { store.setOverride(s.id, on: selected); autoReschedule() }
                }
                if overridden {
                    Button("恢复周期班次", role: .destructive) { store.setOverride(nil, on: selected); autoReschedule() }
                }
            } label: {
                Label("改这一天的班次", systemImage: "pencil")
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(brandBlue.opacity(0.12)).cornerRadius(10)
            }
            markSection
            Text("改完闹钟会自动更新。节假日为国务院公布的 2026-2027 年安排。").font(.caption).foregroundStyle(.secondary)
        }.padding()
    }

    /// 请假 / 调休 / 备注标记
    private var markSection: some View {
        let mark = store.config.mark(on: selected)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ForEach(["请假", "调休", "备注"], id: \.self) { kind in
                    Button {
                        if mark?.kind == kind {
                            store.setMark(nil, on: selected)
                        } else {
                            store.setMark(DayMark(kind: kind, note: mark?.note ?? "",
                                                  silenceAlarm: kind == "请假"),
                                          on: selected)
                        }
                        autoReschedule()
                    } label: {
                        Text(kind).font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                            .background(mark?.kind == kind ? Color.purple : Color.purple.opacity(0.12))
                            .foregroundStyle(mark?.kind == kind ? Color.white : Color.purple)
                            .cornerRadius(10)
                    }
                }
            }
            if let mark {
                HStack {
                    TextField("备注，如：和同事换班", text: $noteDraft)
                        .textFieldStyle(.roundedBorder)
                        .onAppear { noteDraft = mark.note }
                    Button("保存备注") {
                        var m = mark; m.note = noteDraft
                        store.setMark(m, on: selected)
                    }.font(.subheadline)
                }
                Toggle("这一天闹钟不响", isOn: Binding(
                    get: { store.config.mark(on: selected)?.silenceAlarm ?? false },
                    set: { on in
                        var m = mark; m.silenceAlarm = on
                        store.setMark(m, on: selected); autoReschedule()
                    }))
                .font(.subheadline)
                Button("删除标记", role: .destructive) {
                    store.setMark(nil, on: selected); noteDraft = ""; autoReschedule()
                }.font(.subheadline)
            }
        }
    }
}

// MARK: - 闹钟

struct AlarmTab: View {
    @ObservedObject var store: ShiftStore
    @ObservedObject var scheduler: AlarmScheduler

    var body: some View {
        NavigationStack {
            Group {
                if store.config.shifts.isEmpty {
                    VStack(spacing: 16) {
                        EmptyGuide()
                        Text(scheduler.status).font(.footnote).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center).padding(.horizontal, 32)
                        Button("清除全部系统闹钟", role: .destructive) {
                            Task { await scheduler.clearAllAlarms() }
                        }
                        .buttonStyle(.bordered)
                    }
                } else {
                    List {
                        Section("班次闹钟") {
                            ForEach(store.config.shifts) { shift in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Circle().fill(shift.color).frame(width: 12, height: 12)
                                        Text(shift.name).font(.headline)
                                    }
                                    ShiftAlarmControls(
                                        hour: shiftBinding(shift, \.alarmHour),
                                        minute: shiftBinding(shift, \.alarmMinute),
                                        enabled: shiftBinding(shift, \.alarmEnabled),
                                        dayOffset: Binding(
                                            get: { liveShift(shift.id)?.dayOffset ?? shift.dayOffset },
                                            set: { guard var u = liveShift(shift.id) else { return }
                                                   u.alarmDayOffset = $0
                                                   store.updateDefaultShift(u); autoReschedule() }),
                                        soundName: shiftBinding(shift, \.soundName),
                                        soundLabel: shiftBinding(shift, \.soundLabel),
                                        onChange: { autoReschedule() })
                                }.padding(.vertical, 4)
                            }
                        }
                        Section {
                            Text(scheduler.status).font(.footnote).foregroundStyle(.secondary)
                            Text("闹钟一次排足约半年，打开应用或系统后台刷新时会自动往后续排，不用手动操作。改了时间或开关也会自动更新。")
                                .font(.footnote).foregroundStyle(.secondary)
                            Button("清除全部系统闹钟", role: .destructive) {
                                Task { await scheduler.clearAllAlarms() }
                            }
                        }
                    }
                }
            }
            .navigationTitle("倒班闹钟")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(brandBlue, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }
    private func autoReschedule() {
        Task { await scheduler.reschedule(config: store.config,
                                          alarmsOn: store.defaultPlan?.alarmsOn ?? true) }
    }
    /// 按 id 读 store 里的实时班次。不能用 ForEach 捕获的快照：
    /// 选铃声会连写 soundName+soundLabel 两次，用快照第二次会把第一次冲掉。
    private func liveShift(_ id: UUID) -> ShiftType? {
        store.config.shifts.first { $0.id == id }
    }
    private func shiftBinding<T>(_ shift: ShiftType,
                                 _ keyPath: WritableKeyPath<ShiftType, T>) -> Binding<T> {
        Binding(get: { liveShift(shift.id)?[keyPath: keyPath] ?? shift[keyPath: keyPath] },
                set: { guard var u = liveShift(shift.id) else { return }
                       u[keyPath: keyPath] = $0
                       store.updateDefaultShift(u); autoReschedule() })
    }
}

// MARK: - 我的倒班（列表，照参考图1）

struct MineTab: View {
    @ObservedObject var store: ShiftStore
    @ObservedObject var scheduler: AlarmScheduler
    @State private var editingPlan: ShiftPlan?
    @State private var showEditor = false

    var body: some View {
        NavigationStack {
            Group {
                if store.plans.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "calendar.badge.plus")
                            .font(.system(size: 52)).foregroundStyle(.secondary)
                        Text("还没有倒班方案").font(.headline)
                        Text("点右上角 + 新建，设置周期和班次后，日历和闹钟按默认方案走。")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("新建倒班") { startNew() }
                            .buttonStyle(.borderedProminent).tint(brandBlue)
                    }.padding(32)
                } else {
                    List {
                        if let def = store.plans.first(where: { $0.isDefault }) {
                            Section("默认倒班") { planRow(def) }
                        }
                        let others = store.plans.filter { !$0.isDefault }
                        if !others.isEmpty {
                            Section("其他倒班") {
                                ForEach(others) { planRow($0) }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("我的倒班")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(brandBlue, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { startNew() } label: {
                        Image(systemName: "plus").foregroundStyle(.white)
                    }
                }
            }
            .navigationDestination(isPresented: $showEditor) {
                if let plan = editingPlan {
                    PlanEditor(store: store, scheduler: scheduler, plan: plan)
                }
            }
        }
    }


    private func startNew() {
        editingPlan = ShiftPlan()
        showEditor = true
    }

    private func planRow(_ plan: ShiftPlan) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(plan.name)（周期\(plan.cycleDays)天）")
                    .font(.body)
                Text("公司名称：\(plan.company)").foregroundStyle(.secondary).font(.subheadline)
                Text("标签：\(plan.tags)").foregroundStyle(.secondary).font(.subheadline)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 10) {
                Text("周期排班").foregroundStyle(.secondary).font(.subheadline)
                Button {
                    store.setDefault(id: plan.id); Task { await scheduler.reschedule(config: store.config, alarmsOn: store.defaultPlan?.alarmsOn ?? true) }
                } label: {
                    Image(systemName: plan.isDefault ? "star.fill" : "star")
                        .foregroundStyle(plan.isDefault ? .yellow : .secondary)
                        .font(.title3)
                }.buttonStyle(.plain)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { editingPlan = plan; showEditor = true }
        .swipeActions(edge: .trailing) {
            Button("删除", role: .destructive) { store.deletePlan(id: plan.id); Task { await scheduler.reschedule(config: store.config, alarmsOn: store.defaultPlan?.alarmsOn ?? true) } }
        }
    }
}

// MARK: - 自定义排班（编辑页，照参考图2）

struct PlanEditor: View {
    @ObservedObject var store: ShiftStore
    @ObservedObject var scheduler: AlarmScheduler
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ShiftPlan
    @State private var showMore = false
    @State private var errorText: String?
    /// 选了「自定义」（或已有非下拉班次名如白班）的天，显示输入框
    @State private var customDayIDs: Set<UUID>

    static let presetNames = ["中班", "早班", "夜班", "休班"]

    init(store: ShiftStore, scheduler: AlarmScheduler, plan: ShiftPlan) {
        self.store = store
        self.scheduler = scheduler
        // 旧数据兼容：多个规则组合并成一条逐天序列，应用次数按 1 处理
        var normalized = plan
        let allDays = plan.ruleGroups.flatMap { $0.days }
        var group = plan.ruleGroups.first ?? RuleGroup()
        group.days = allDays.isEmpty ? [DayRule()] : allDays
        group.applyCount = 1
        normalized.ruleGroups = [group]
        _draft = State(initialValue: normalized)
        _customDayIDs = State(initialValue: Set(group.days.filter {
            let n = $0.name.trimmingCharacters(in: .whitespaces)
            return !n.isEmpty && !Self.presetNames.contains(n)
        }.map(\.id)))
    }

    var body: some View {
        List {
            Section {
                requiredRow("倒班名称") {
                    TextField("请输入倒班名称", text: $draft.name)
                        .multilineTextAlignment(.center)
                }
            }
            ForEach($draft.ruleGroups) { $group in
                Section {
                    HStack {
                        requiredLabel("周期设置")
                        Spacer()
                        Button { setDayCount($group, group.days.count - 1) } label: {
                            Image(systemName: "minus.circle").font(.title2).foregroundStyle(brandBlue)
                        }.buttonStyle(.plain).disabled(group.days.count <= 1)
                        Text("\(group.days.count)天").frame(minWidth: 52)
                        Button { setDayCount($group, group.days.count + 1) } label: {
                            Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(brandBlue)
                        }.buttonStyle(.plain).disabled(group.days.count >= 31)
                    }
                    ForEach(Array($group.days.enumerated()), id: \.element.id) { i, $day in
                        VStack(spacing: 6) {
                            HStack(spacing: 8) {
                                Text("第\(i + 1)天").frame(width: 52, alignment: .leading)
                                Menu {
                                    ForEach(Self.presetNames, id: \.self) { name in
                                        Button(name) {
                                            day.name = name
                                            customDayIDs.remove(day.id)
                                        }
                                    }
                                    Button("自定义") {
                                        if Self.presetNames.contains(day.name) { day.name = "" }
                                        customDayIDs.insert(day.id)
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(day.name.isEmpty ? "选择班次" : day.name)
                                            .foregroundStyle(day.name.isEmpty ? .secondary : .primary)
                                        Image(systemName: "chevron.up.chevron.down")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .overlay(RoundedRectangle(cornerRadius: 4)
                                        .stroke(Color(.systemGray4)))
                                }
                            }
                            if customDayIDs.contains(day.id) {
                                HStack(spacing: 8) {
                                    Spacer().frame(width: 52)
                                    TextField("输入自定义班次名称", text: $day.name)
                                        .multilineTextAlignment(.center)
                                        .padding(.vertical, 6)
                                        .overlay(RoundedRectangle(cornerRadius: 4)
                                            .stroke(Color(.systemGray4)))
                                }
                            }
                        }
                    }
                }
            }
            Section {
                Toggle("是否设置为默认倒班", isOn: $draft.isDefault)
                Toggle("是否开启倒班闹钟", isOn: Binding(
                    get: { draft.alarmsOn },
                    set: { draft.alarmEnabled = $0 }))
                if draft.alarmsOn {
                    if uniqueShiftNames.isEmpty {
                        Text("先在上面填好班次名称，这里会按班次显示闹钟选项。")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(uniqueShiftNames, id: \.self) { name in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(name).font(.headline)
                            ShiftAlarmControls(
                                hour: Binding(get: { firstDay(name)?.alarmHour ?? 7 },
                                              set: { setShiftAlarm(name, hour: $0) }),
                                minute: Binding(get: { firstDay(name)?.alarmMinute ?? 0 },
                                                set: { setShiftAlarm(name, minute: $0) }),
                                enabled: Binding(get: { shiftAlarmOn(name) },
                                                 set: { setShiftAlarm(name, enabled: $0) }),
                                dayOffset: Binding(get: { firstDay(name)?.alarmDayOffset ?? 0 },
                                                   set: { setShiftAlarm(name, dayOffset: $0) }),
                                soundName: Binding(get: { firstDay(name)?.soundName },
                                                   set: { setShiftAlarm(name, soundName: .some($0)) }),
                                soundLabel: Binding(get: { firstDay(name)?.soundLabel },
                                                    set: { setShiftAlarm(name, soundLabel: .some($0)) }))
                        }.padding(.vertical, 4)
                    }
                }
            }
            Section {
                Button {
                    withAnimation { showMore.toggle() }
                } label: {
                    HStack { Spacer()
                        Label("更多信息", systemImage: showMore ? "chevron.up" : "chevron.down")
                            .foregroundStyle(brandBlue)
                        Spacer() }
                }
                if showMore {
                    HStack {
                        Text("公司名称"); Spacer()
                        TextField("请输入公司名称", text: $draft.company)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("标签"); Spacer()
                        TextField("请输入标签", text: $draft.tags)
                            .multilineTextAlignment(.trailing)
                    }
                    DatePicker("周期起点（第1天）", selection: anchorBinding,
                               displayedComponents: .date)
                    Text("周期起点对应第 1 天，日历按此往前后推算；闹钟在「是否开启倒班闹钟」里按班次设置：响铃日期可选当天/前一天/后一天（如夜班提前一天上，就选前一天）。保存后闹钟自动更新。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let errorText {
                Section { Text(errorText).foregroundStyle(.red).font(.subheadline) }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("自定义排班")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(brandBlue, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("保存") { save() }.foregroundStyle(.white).bold()
            }
        }
    }

    private func requiredLabel(_ text: String) -> some View {
        HStack(spacing: 4) {
            Text("*").foregroundStyle(.red).font(.caption)
            Text(text)
        }
    }
    private func requiredRow<Content: View>(_ title: String,
                                            @ViewBuilder content: () -> Content) -> some View {
        HStack {
            requiredLabel(title)
            Spacer()
            content().frame(maxWidth: 220)
                .padding(.vertical, 6)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(.systemGray4)))
        }
    }
    private func setDayCount(_ group: Binding<RuleGroup>, _ count: Int) {
        let n = min(31, max(1, count))
        while group.wrappedValue.days.count < n { group.wrappedValue.days.append(DayRule()) }
        while group.wrappedValue.days.count > n { group.wrappedValue.days.removeLast() }
    }
    private var anchorBinding: Binding<Date> {
        Binding(get: { Date(timeIntervalSince1970: draft.config.anchorTime) },
                set: { draft.config.anchorTime =
                    Calendar.current.startOfDay(for: $0).timeIntervalSince1970 })
    }
    /// 排班里出现的班次（去重、按出现顺序）
    private var uniqueShiftNames: [String] {
        var seen: [String] = []
        for g in draft.ruleGroups {
            for d in g.days {
                let n = d.name.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty && !seen.contains(n) { seen.append(n) }
            }
        }
        return seen
    }
    private func firstDay(_ name: String) -> DayRule? {
        for g in draft.ruleGroups {
            if let d = g.days.first(where: {
                $0.name.trimmingCharacters(in: .whitespaces) == name }) { return d }
        }
        return nil
    }
    private func shiftAlarmOn(_ name: String) -> Bool { firstDay(name)?.alarmEnabled ?? true }
    private func setShiftAlarm(_ name: String, enabled: Bool? = nil,
                               hour: Int? = nil, minute: Int? = nil,
                               dayOffset: Int? = nil,
                               soundName: String?? = nil,
                               soundLabel: String?? = nil) {
        for g in draft.ruleGroups.indices {
            for d in draft.ruleGroups[g].days.indices
            where draft.ruleGroups[g].days[d].name.trimmingCharacters(in: .whitespaces) == name {
                if let enabled { draft.ruleGroups[g].days[d].alarmEnabled = enabled }
                if let hour { draft.ruleGroups[g].days[d].alarmHour = hour }
                if let minute { draft.ruleGroups[g].days[d].alarmMinute = minute }
                if let dayOffset { draft.ruleGroups[g].days[d].alarmDayOffset = dayOffset }
                if let soundName { draft.ruleGroups[g].days[d].soundName = soundName }
                if let soundLabel { draft.ruleGroups[g].days[d].soundLabel = soundLabel }
            }
        }
    }
    private func save() {
        if draft.name.trimmingCharacters(in: .whitespaces).isEmpty {
            errorText = "请填写倒班名称"; return
        }
        for g in draft.ruleGroups {
            if g.days.contains(where: { $0.name.trimmingCharacters(in: .whitespaces).isEmpty }) {
                errorText = "请把每一天的班次名称选完整"; return
            }
        }
        store.savePlan(draft)
        Task { await scheduler.reschedule(config: store.config,
                                          alarmsOn: store.defaultPlan?.alarmsOn ?? true) }
        dismiss()
    }
}
