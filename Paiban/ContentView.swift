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
            Text("到「我的」里新建倒班方案，设置好周期和班次，日历和闹钟就会按你的排班显示。")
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
                            ForEach(store.config.shifts) { shift in
                                HStack {
                                    Circle().fill(shift.color).frame(width: 12, height: 12)
                                    Text(shift.name)
                                    Spacer()
                                    DatePicker("", selection: timeBinding(shift), displayedComponents: .hourAndMinute)
                                        .labelsHidden().disabled(!shift.alarmEnabled)
                                    Toggle("", isOn: Binding(
                                        get: { shift.alarmEnabled },
                                        set: { var u = shift; u.alarmEnabled = $0; store.updateDefaultShift(u) }))
                                        .labelsHidden()
                                }
                            }
                        }
                        Section {
                            Button("按排班排未来36天真闹钟") {
                                Task { await scheduler.reschedule(config: store.config, alarmsOn: store.defaultPlan?.alarmsOn ?? true) }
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
                        Task { await scheduler.reschedule(config: store.config, alarmsOn: store.defaultPlan?.alarmsOn ?? true) }
                    } label: { Image(systemName: "plus").foregroundStyle(.white) }
                }
            }
        }
    }
    private func timeBinding(_ shift: ShiftType) -> Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: shift.alarmHour,
                                      minute: shift.alarmMinute, second: 0, of: Date()) ?? Date()
            },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                var u = shift
                u.alarmHour = c.hour ?? 7
                u.alarmMinute = c.minute ?? 0
                store.updateDefaultShift(u)
            })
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
                        Section {
                            Button("按默认方案排未来36天真闹钟") {
                                Task { await scheduler.reschedule(config: store.config, alarmsOn: store.defaultPlan?.alarmsOn ?? true) }
                            }.font(.headline)
                            Text(scheduler.status).font(.footnote).foregroundStyle(.secondary)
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
                    PlanEditor(store: store, plan: plan)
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
                Text("\(plan.name) (周期\(plan.cycleDays)天，班组：\(plan.teams.count))")
                    .font(.body)
                Text("公司名称：\(plan.company)").foregroundStyle(.secondary).font(.subheadline)
                Text("标签：\(plan.tags)").foregroundStyle(.secondary).font(.subheadline)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 10) {
                Text("周期排班").foregroundStyle(.secondary).font(.subheadline)
                Button {
                    store.setDefault(id: plan.id)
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
            Button("删除", role: .destructive) { store.deletePlan(id: plan.id) }
        }
    }
}

// MARK: - 自定义排班（编辑页，照参考图2）

struct PlanEditor: View {
    @ObservedObject var store: ShiftStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ShiftPlan
    @State private var showMore = false
    @State private var errorText: String?

    init(store: ShiftStore, plan: ShiftPlan) {
        self.store = store
        _draft = State(initialValue: plan)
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
                        requiredLabel("规则组设置")
                        Spacer()
                        if draft.ruleGroups.count > 1 {
                            Button {
                                draft.ruleGroups.removeAll { $0.id == group.id }
                            } label: {
                                Image(systemName: "xmark.circle").foregroundStyle(.secondary)
                            }.buttonStyle(.plain)
                        }
                    }
                    requiredRow("规则组名称") {
                        TextField("请输入规则组名称", text: $group.name)
                            .multilineTextAlignment(.center)
                    }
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
                        HStack(spacing: 8) {
                            Text("第\(i + 1)天").frame(width: 52, alignment: .leading)
                            TextField("输入班次名称", text: $day.name)
                                .multilineTextAlignment(.center)
                                .padding(.vertical, 6)
                                .overlay(RoundedRectangle(cornerRadius: 4)
                                    .stroke(Color(.systemGray4)))
                            DatePicker("", selection: dayTimeBinding($day),
                                       displayedComponents: .hourAndMinute)
                                .labelsHidden()
                            Toggle("", isOn: $day.alarmEnabled).labelsHidden()
                        }
                    }
                    HStack {
                        requiredLabel("应用次数")
                        Spacer()
                        Stepper("\(group.applyCount)次", value: $group.applyCount, in: 1...12)
                            .fixedSize()
                    }
                }
            }
            Section {
                Button {
                    draft.ruleGroups.append(RuleGroup())
                } label: {
                    HStack { Spacer()
                        Label("添加规则组", systemImage: "plus.circle")
                            .foregroundStyle(.primary)
                        Spacer() }
                }
            }
            ForEach($draft.teams) { $team in
                Section {
                    HStack {
                        requiredLabel("我的班组")
                        Image(systemName: "star.fill").foregroundStyle(.yellow)
                        Spacer()
                        if draft.teams.count > 1 {
                            Button {
                                draft.teams.removeAll { $0.id == team.id }
                            } label: {
                                Image(systemName: "xmark.circle").foregroundStyle(.secondary)
                            }.buttonStyle(.plain)
                        }
                    }
                    requiredRow("班组名称") {
                        TextField("请输入班组名称", text: $team.name)
                            .multilineTextAlignment(.center)
                    }
                    HStack {
                        Text("参与人员")
                        Spacer()
                        TextField("选择人员", text: $team.members)
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                Button {
                    draft.teams.append(ShiftTeam())
                } label: {
                    HStack { Spacer()
                        Label("其他班组设置", systemImage: "plus.circle")
                            .foregroundStyle(.primary)
                        Spacer() }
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
                        HStack {
                            Text(name)
                            Spacer()
                            DatePicker("", selection: shiftTimeBinding(name),
                                       displayedComponents: .hourAndMinute)
                                .labelsHidden()
                                .disabled(!shiftAlarmOn(name))
                            Toggle("", isOn: Binding(
                                get: { shiftAlarmOn(name) },
                                set: { setShiftAlarm(name, enabled: $0) }))
                                .labelsHidden()
                        }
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
                    Text("周期起点对应规则组第 1 天，日历按此往前后推算；班次旁的开关控制该班次是否响闹钟，时间为闹钟时间。")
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
    private func dayTimeBinding(_ day: Binding<DayRule>) -> Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: day.wrappedValue.alarmHour,
                                      minute: day.wrappedValue.alarmMinute,
                                      second: 0, of: Date()) ?? Date()
            },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                day.wrappedValue.alarmHour = c.hour ?? 7
                day.wrappedValue.alarmMinute = c.minute ?? 0
            })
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
                               hour: Int? = nil, minute: Int? = nil) {
        for g in draft.ruleGroups.indices {
            for d in draft.ruleGroups[g].days.indices
            where draft.ruleGroups[g].days[d].name.trimmingCharacters(in: .whitespaces) == name {
                if let enabled { draft.ruleGroups[g].days[d].alarmEnabled = enabled }
                if let hour { draft.ruleGroups[g].days[d].alarmHour = hour }
                if let minute { draft.ruleGroups[g].days[d].alarmMinute = minute }
            }
        }
    }
    private func shiftTimeBinding(_ name: String) -> Binding<Date> {
        Binding(
            get: {
                let d = firstDay(name)
                return Calendar.current.date(bySettingHour: d?.alarmHour ?? 7,
                                             minute: d?.alarmMinute ?? 0,
                                             second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                setShiftAlarm(name, hour: c.hour ?? 7, minute: c.minute ?? 0)
            })
    }
    private func save() {
        if draft.name.trimmingCharacters(in: .whitespaces).isEmpty {
            errorText = "请填写倒班名称"; return
        }
        for g in draft.ruleGroups {
            if g.name.trimmingCharacters(in: .whitespaces).isEmpty {
                errorText = "请填写规则组名称"; return
            }
            if g.days.contains(where: { $0.name.trimmingCharacters(in: .whitespaces).isEmpty }) {
                errorText = "请把每一天的班次名称填完整"; return
            }
        }
        for t in draft.teams where t.name.trimmingCharacters(in: .whitespaces).isEmpty {
            errorText = "请填写班组名称"; return
        }
        store.savePlan(draft)
        dismiss()
    }
}
