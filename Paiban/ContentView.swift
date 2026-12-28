import SwiftUI

struct ContentView: View {
    @StateObject private var scheduler = AlarmScheduler()
    @AppStorage("anchorTime") private var anchorTime: Double = ShiftEngine.defaultAnchor.timeIntervalSince1970
    @State private var wakeZhong = Date()
    @State private var wakeBai = Date()
    @State private var wakeYe = Date()

    private var anchor: Date { Date(timeIntervalSince1970: anchorTime) }

    var body: some View {
        NavigationStack {
            List {
                Section("今天") {
                    let today = ShiftEngine.shift(on: Date(), anchor: anchor)
                    HStack {
                        Text("\(today.label) 第\(ShiftEngine.dayIndexInBlock(on: Date(), anchor: anchor))天")
                            .font(.title2.bold())
                        Spacer()
                        Text(wakeText(today)).foregroundStyle(.secondary)
                    }
                }
                Section("未来12天") {
                    ForEach(0..<12, id: \.self) { offset in
                        let day = Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()
                        let shift = ShiftEngine.shift(on: day, anchor: anchor)
                        HStack {
                            Text(day, format: .dateTime.month().day().weekday(.abbreviated))
                            Spacer()
                            Text(shift.label).bold()
                            Text(wakeText(shift)).foregroundStyle(.secondary).frame(width: 70, alignment: .trailing)
                        }
                    }
                }
                Section("起床闹钟") {
                    DatePicker("中班", selection: $wakeZhong, displayedComponents: .hourAndMinute)
                    DatePicker("白班", selection: $wakeBai, displayedComponents: .hourAndMinute)
                    DatePicker("夜班", selection: $wakeYe, displayedComponents: .hourAndMinute)
                    Text("休班不响").foregroundStyle(.secondary)
                }
                Section("排班起点（中班第1天）") {
                    DatePicker("起点日期", selection: Binding(
                        get: { anchor },
                        set: { anchorTime = $0.timeIntervalSince1970 }),
                        displayedComponents: .date)
                }
                Section {
                    Button("按排班排未来36天真闹钟") { Task { await apply() } }
                        .font(.headline)
                    Text(scheduler.status).font(.footnote).foregroundStyle(.secondary)
                    Text("闹钟走系统 AlarmKit：静音、勿扰也能响，App 关了也响。改了时间或起点后，点上面按钮重新排。至少每36天打开一次 App 续排。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("排班闹钟")
            .onAppear { loadWakeTimes() }
        }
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
