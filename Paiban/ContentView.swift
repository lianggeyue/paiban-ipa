import SwiftUI

private let brandBlue = Color(red: 0, green: 0.627, blue: 0.914) // #00A0E9

struct ContentView: View {
    @StateObject private var store = ShiftStore()
    @StateObject private var scheduler = AlarmScheduler()
    var body: some View {
        TabView {
            CalendarTab(store: store)
                .tabItem { Label("日历", systemImage: "calendar") }
            AlarmTab(store: store, scheduler: scheduler)
                .tabItem { Label("闹钟", systemImage: "alarm") }
            MineTab(store: store, scheduler: scheduler)
                .tabItem { Label("我的", systemImage: "person") }
        }
        .tint(brandBlue)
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
            Text("到「我的」里添加班次、排好轮班周期和起点，日历和闹钟就会按你的排班显示。")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.padding(32)
    }
}

// MARK: - 日历

struct CalendarTab: View {
    @ObservedObject var store: ShiftStore
    @State private var monthOffset = 0
    @State private var selected = Calendar.current.startOfDay(for: Date())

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
                Text(today, format: .dateTime.month().day().weekday(.wide))
                    .font(.subheadline).opacity(0.9)
                Text(shift?.name ?? "未设置班次").font(.largeTitle.bold())
                if let s = shift {
                    Text(s.alarmEnabled ? "闹钟 \(s.alarmText)" : "不响闹钟").font(.subheadline)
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
            Text(monthDate, format: .dateTime.year().month()).font(.headline)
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
                VStack(spacing: 2) {
                    Text("\(cal.component(.day, from: day))")
                        .font(.title3).fontWeight(isToday ? .bold : .regular)
                    Text(lunarText(day)).font(.caption2).foregroundStyle(.secondary)
                    Text(shift?.name ?? " ")
                        .font(.caption2).lineLimit(1)
                        .foregroundStyle(shift?.color ?? .secondary)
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

    private func lunarText(_ date: Date) -> String {
        let lunar = Calendar(identifier: .chinese)
        let d = lunar.component(.day, from: date)
        if d == 1 {
            let m = lunar.component(.month, from: date)
            let names = ["正月","二月","三月","四月","五月","六月","七月","八月","九月","十月","冬月","腊月"]
            return names.indices.contains(m - 1) ? names[m - 1] : "初一"
        }
        let tens = ["初","十","廿","三十"]
        let ones = ["","一","二","三","四","五","六","七","八","九","十"]
        if d == 10 { return "初十" }
        if d == 20 { return "二十" }
        if d == 30 { return "三十" }
        return tens[(d - 1) / 10] + ones[d % 10]
    }

    private var detailCard: some View {
        let shift = ShiftEngine.shift(on: selected, config: store.config)
        let overridden = ShiftEngine.isOverride(on: selected, config: store.config)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(selected, format: .dateTime.year().month().day().weekday(.wide)).font(.headline)
                Spacer()
                if overridden { Text("已手动改").font(.caption).foregroundStyle(.orange) }
            }
            HStack {
                Circle().fill(shift?.color ?? .gray).frame(width: 14, height: 14)
                Text(shift?.name ?? "无班次").font(.title3.bold())
                Spacer()
                if let s = shift { Text(s.alarmEnabled ? "闹钟 \(s.alarmText)" : "不响").foregroundStyle(.secondary) }
            }
            Menu {
                ForEach(store.config.shifts) { s in
                    Button(s.name) { store.setOverride(s.id, on: selected) }
                }
                if overridden {
                    Button("恢复周期班次", role: .destructive) { store.setOverride(nil, on: selected) }
                }
            } label: {
                Label("改这一天的班次", systemImage: "pencil")
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(brandBlue.opacity(0.12)).cornerRadius(10)
            }
            Text("改完记得去「闹钟」页重新排闹钟。").font(.caption).foregroundStyle(.secondary)
        }.padding()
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
                    EmptyGuide()
                } else {
                    List {
                        Section("班次闹钟") {
                            ForEach($store.config.shifts) { $shift in
                                HStack {
                                    Circle().fill(shift.color).frame(width: 12, height: 12)
                                    Text(shift.name)
                                    Spacer()
                                    DatePicker("", selection: timeBinding($shift), displayedComponents: .hourAndMinute)
                                        .labelsHidden().disabled(!shift.alarmEnabled)
                                    Toggle("", isOn: $shift.alarmEnabled).labelsHidden()
                                }
                            }
                        }
                        Section {
                            Button("按排班排未来36天真闹钟") {
                                Task { await scheduler.reschedule(config: store.config) }
                            }.font(.headline)
                            Text(scheduler.status).font(.footnote).foregroundStyle(.secondary)
                            Text("改了班次、周期或闹钟时间后，点上面重新排。至少每36天打开一次续排。")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("倒班闹钟")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(brandBlue, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await scheduler.reschedule(config: store.config) }
                    } label: { Image(systemName: "plus").foregroundStyle(.white) }
                }
            }
        }
    }
    private func timeBinding(_ shift: Binding<ShiftType>) -> Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: shift.wrappedValue.alarmHour,
                                      minute: shift.wrappedValue.alarmMinute, second: 0, of: Date()) ?? Date()
            },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                shift.wrappedValue.alarmHour = c.hour ?? 7
                shift.wrappedValue.alarmMinute = c.minute ?? 0
            })
    }
}

// MARK: - 我的（班次设置）

struct MineTab: View {
    @ObservedObject var store: ShiftStore
    @ObservedObject var scheduler: AlarmScheduler
    @State private var editing: ShiftType?
    @State private var addingNew = false
    @State private var editMode: EditMode = .inactive

    var body: some View {
        NavigationStack {
            List {
                Section("班次设置") {
                    if store.config.shifts.isEmpty {
                        Text("还没有班次，点下面添加，比如中班、白班、夜班、休班。")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(store.config.shifts) { s in
                        Button { editing = s } label: {
                            HStack {
                                Circle().fill(s.color).frame(width: 14, height: 14)
                                Text(s.name).foregroundStyle(.primary)
                                Spacer()
                                Text(s.alarmEnabled ? "闹钟 \(s.alarmText)" : "不响")
                                    .foregroundStyle(.secondary).font(.subheadline)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { idx in
                        for i in idx { store.deleteShift(id: store.config.shifts[i].id) }
                    }
                    Button { addingNew = true } label: {
                        Label("添加班次", systemImage: "plus.circle.fill")
                    }
                }

                Section("轮班周期（按天顺序）") {
                    if store.config.cycle.isEmpty {
                        Text("周期为空，从下面把班次按顺序加进来，比如中、中、中、白、白、白、夜、夜、夜、休、休、休。")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(store.config.cycle.enumerated()), id: \.offset) { i, sid in
                        HStack {
                            Text("第\(i + 1)天").foregroundStyle(.secondary)
                            Circle().fill(store.config.shiftType(id: sid)?.color ?? .gray)
                                .frame(width: 12, height: 12)
                            Text(store.config.shiftType(id: sid)?.name ?? "已删除班次")
                        }
                    }
                    .onDelete { store.config.cycle.remove(atOffsets: $0) }
                    .onMove { store.config.cycle.move(fromOffsets: $0, toOffset: $1) }
                    if !store.config.shifts.isEmpty {
                        Menu {
                            ForEach(store.config.shifts) { s in
                                Button(s.name) { store.config.cycle.append(s.id) }
                            }
                        } label: { Label("往周期里加一天", systemImage: "plus.circle") }
                    }
                    if !store.config.cycle.isEmpty {
                        Text("共 \(store.config.cycle.count) 天一轮。左滑删除，点右上「编辑」拖动排序。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section("周期起点") {
                    DatePicker("周期第1天", selection: anchorBinding, displayedComponents: .date)
                    Text("这一天对应周期序列的第 1 天，日历按此往前后推算。")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section {
                    Button("保存后按排班排未来36天真闹钟") {
                        Task { await scheduler.reschedule(config: store.config) }
                    }.font(.headline)
                    Text(scheduler.status).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .environment(\.editMode, $editMode)
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(brandBlue, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { EditButton().foregroundStyle(.white) }
            }
            .sheet(item: $editing) { s in
                ShiftEditor(shift: s) { updated in
                    if let i = store.config.shifts.firstIndex(where: { $0.id == updated.id }) {
                        store.config.shifts[i] = updated
                    }
                }
            }
            .sheet(isPresented: $addingNew) {
                ShiftEditor(shift: ShiftType(name: "", colorHex: "#00A0E9")) { new in
                    store.config.shifts.append(new)
                }
            }
        }
    }
    private var anchorBinding: Binding<Date> {
        Binding(get: { Date(timeIntervalSince1970: store.config.anchorTime) },
                set: { store.config.anchorTime = Calendar.current.startOfDay(for: $0).timeIntervalSince1970 })
    }
}

struct ShiftEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var shift: ShiftType
    var onSave: (ShiftType) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("班次") {
                    TextField("班次名称，如中班", text: $shift.name)
                    ColorPicker("颜色", selection: colorBinding, supportsOpacity: false)
                }
                Section("闹钟") {
                    Toggle("响闹钟", isOn: $shift.alarmEnabled)
                    if shift.alarmEnabled {
                        DatePicker("闹钟时间", selection: timeBinding, displayedComponents: .hourAndMinute)
                    }
                }
            }
            .navigationTitle(shift.name.isEmpty ? "添加班次" : "编辑班次")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { onSave(shift); dismiss() }
                        .disabled(shift.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
    private var colorBinding: Binding<Color> {
        Binding(get: { shift.color }, set: { shift.colorHex = $0.hexString })
    }
    private var timeBinding: Binding<Date> {
        Binding(get: {
            Calendar.current.date(bySettingHour: shift.alarmHour, minute: shift.alarmMinute,
                                  second: 0, of: Date()) ?? Date()
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            shift.alarmHour = c.hour ?? 7; shift.alarmMinute = c.minute ?? 0
        })
    }
}
