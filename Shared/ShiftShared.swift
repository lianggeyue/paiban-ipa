import Foundation
import SwiftUI
import Combine
import WidgetKit
import Security
#if canImport(AlarmKit)
import AlarmKit
#endif

// MARK: - 用户自建班次模型（无任何预设）

struct ShiftType: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var colorHex: String
    var alarmEnabled: Bool = false
    var alarmHour: Int = 7
    var alarmMinute: Int = 0
    /// 响铃日期偏移：0=当天（默认），-1=前一天，1=后一天（可选以兼容旧数据）
    var alarmDayOffset: Int? = nil
    /// 铃声文件名（内置 paiban-*.wav 或 Library/Sounds 里的本地铃声）；nil=系统默认
    var soundName: String? = nil
    var soundLabel: String? = nil

    var dayOffset: Int { alarmDayOffset ?? 0 }
    var dayOffsetText: String {
        switch dayOffset { case -1: return "前一天"; case 1: return "后一天"; default: return "当天" }
    }

    var color: Color { Color(hex: colorHex) }
    var alarmText: String { String(format: "%02d:%02d", alarmHour, alarmMinute) }
}

struct ShiftConfig: Codable {
    var shifts: [ShiftType] = []
    /// 轮班周期序列：班次 id 按天顺序，如 [中,中,中,白,白,白]
    var cycle: [UUID] = []
    /// 周期第 1 天日期（timeIntervalSince1970）
    var anchorTime: Double = Date().timeIntervalSince1970
    /// 单日覆盖：yyyy-MM-dd -> 班次 id
    var overrides: [String: UUID] = [:]
    /// 单日标记：yyyy-MM-dd -> 请假/调休/备注（可选以兼容旧数据，随共享数据同步小组件）
    var marks: [String: DayMark]? = nil
    var dayMarks: [String: DayMark] { marks ?? [:] }
    func mark(on date: Date) -> DayMark? { dayMarks[ShiftEngine.dayKey(date)] }

    var isConfigured: Bool { !shifts.isEmpty && !cycle.isEmpty }
    func shiftType(id: UUID) -> ShiftType? { shifts.first { $0.id == id } }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }
    var hexString: String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

enum ShiftEngine {
    static func dayKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    /// 某天的班次：单日覆盖优先，其次按周期推算；未设置返回 nil
    static func shift(on date: Date, config: ShiftConfig) -> ShiftType? {
        if let oid = config.overrides[dayKey(date)], let s = config.shiftType(id: oid) { return s }
        guard !config.cycle.isEmpty else { return nil }
        let cal = Calendar.current
        let anchor = Date(timeIntervalSince1970: config.anchorTime)
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: anchor),
                                      to: cal.startOfDay(for: date)).day ?? 0
        let n = config.cycle.count
        let idx = ((days % n) + n) % n
        return config.shiftType(id: config.cycle[idx])
    }
    static func isOverride(on date: Date, config: ShiftConfig) -> Bool {
        config.overrides[dayKey(date)] != nil
    }
}


/// 单日标记（调班换班靠单日覆盖，标记记录请假/调休/备注）
struct DayMark: Codable, Hashable {
    var kind: String = "备注"          // 请假 / 调休 / 备注
    var note: String = ""
    var silenceAlarm: Bool = false    // 请假默认当天不响闹钟，可改
    var shortText: String { String(kind.prefix(1)) }
}

// MARK: - 中国法定节假日与调休（国务院办公厅公布安排）
// 2026 年：国办发明电〔2025〕7号；2027 年：国办发明电〔2026〕10号。
// 未公布年份（2028 起）不标注，等公布后更新数据。

enum ChinaHoliday {
    struct Info { var name: String?; var isRest: Bool; var isWorkday: Bool }
    // 放假区间：(开始, 结束, 节日名)
    private static let rests: [(String, String, String)] = [
        ("2026-01-01","2026-01-03","元旦"), ("2026-02-15","2026-02-23","春节"),
        ("2026-04-04","2026-04-06","清明"), ("2026-05-01","2026-05-05","劳动节"),
        ("2026-06-19","2026-06-21","端午"), ("2026-09-25","2026-09-27","中秋"),
        ("2026-10-01","2026-10-07","国庆"),
        ("2027-01-01","2027-01-03","元旦"), ("2027-02-05","2027-02-13","春节"),
        ("2027-04-03","2027-04-05","清明"), ("2027-05-01","2027-05-05","劳动节"),
        ("2027-06-09","2027-06-09","端午"), ("2027-09-15","2027-09-15","中秋"),
        ("2027-10-01","2027-10-07","国庆"),
    ]
    // 调休上班日
    private static let workdays: Set<String> = [
        "2026-01-04","2026-02-14","2026-02-28","2026-05-09","2026-09-20","2026-10-10",
        "2027-01-31","2027-02-14","2027-05-08","2027-09-26","2027-10-09",
    ]
    static func info(on date: Date) -> Info? {
        let key = ShiftEngine.dayKey(date)
        if workdays.contains(key) { return Info(name: nil, isRest: false, isWorkday: true) }
        for (start, end, name) in rests where key >= start && key <= end {
            return Info(name: key == start ? name : nil, isRest: true, isWorkday: false)
        }
        return nil
    }
}

// MARK: - 中文日期 / 农历（不跟随系统语言，界面全中文）

enum ChineseDate {
    static let weekdays = ["星期日","星期一","星期二","星期三","星期四","星期五","星期六"]
    static func weekday(_ date: Date) -> String {
        weekdays[Calendar.current.component(.weekday, from: date) - 1]
    }
    static func monthDayWeekday(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(c.month ?? 0)月\(c.day ?? 0)日 \(weekday(date))"
    }
    static func yearMonth(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month], from: date)
        return "\(c.year ?? 0)年\(c.month ?? 0)月"
    }
    static func full(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)年\(c.month ?? 0)月\(c.day ?? 0)日 \(weekday(date))"
    }
    static func lunar(_ date: Date) -> String {
        let lunar = Calendar(identifier: .chinese)
        let d = lunar.component(.day, from: date)
        if d == 1 {
            let m = lunar.component(.month, from: date)
            let names = ["正月","二月","三月","四月","五月","六月","七月","八月","九月","十月","冬月","腊月"]
            return names.indices.contains(m - 1) ? names[m - 1] : "初一"
        }
        if d == 10 { return "初十" }
        if d == 20 { return "二十" }
        if d == 30 { return "三十" }
        let tens = ["初","十","廿","三十"]
        let ones = ["","一","二","三","四","五","六","七","八","九","十"]
        return tens[(d - 1) / 10] + ones[d % 10]
    }
}

// MARK: - App Groups 共享（小组件读默认方案，多组并存兼容两种签名）
//
// entitlements 同时声明 6 个组：免费 ID 用的 group.com.wangpeng.paiban，
// 以及付费证书描述文件预设的 group.9507a057eae91393.1~.5。
// 哪种证书签名，签名工具就只保留描述文件里有的组；应用把方案写入
// 每一个可用的共享容器，小组件依次读每个容器，读到即用，两种签名都免设置。

enum SharedStore {
    static let appGroups = ["group.com.wangpeng.paiban",
                            "group.9507a057eae91393.1",
                            "group.9507a057eae91393.2",
                            "group.9507a057eae91393.3",
                            "group.9507a057eae91393.4",
                            "group.9507a057eae91393.5"]
    static let plansKey = "shiftPlans.v4"
    /// 签名真正带上的组（有共享容器才算可用）
    static var availableGroups: [String] {
        appGroups.filter {
            FileManager.default
                .containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        }
    }
    /// 组的中文短名（自检显示用）
    static func shortName(_ group: String) -> String {
        if group == "group.com.wangpeng.paiban" { return "免费组" }
        if let n = group.split(separator: ".").last { return "证书组\(n)" }
        return group
    }
    private static func decode(_ data: Data?) -> [ShiftPlan]? {
        guard let data,
              let plans = try? JSONDecoder().decode([ShiftPlan].self, from: data),
              !plans.isEmpty else { return nil }
        return plans
    }
    /// 依次读每个可用容器，读到方案即返回
    private static func plansFromGroups() -> [ShiftPlan]? {
        for group in availableGroups {
            if let plans = decode(UserDefaults(suiteName: group)?.data(forKey: plansKey)) {
                return plans
            }
        }
        return nil
    }
    /// 把方案写入每一个可用的共享容器
    static func writeToGroups(_ data: Data) {
        for group in availableGroups {
            UserDefaults(suiteName: group)?.set(data, forKey: plansKey)
        }
    }
    /// 应用内读取：App Groups（任一组）> 本地 > 钥匙串（恢复）
    static func loadPlans() -> [ShiftPlan]? {
        plansFromGroups()
            ?? decode(UserDefaults.standard.data(forKey: plansKey))
            ?? decode(KeychainStore.read())
    }
    /// 小组件读取顺序：App Groups（任一组）> 钥匙串 > 手填参数（手填在小组件侧处理）
    static func defaultConfig() -> ShiftConfig? {
        let plans = plansFromGroups() ?? decode(KeychainStore.read())
        guard let plans else { return nil }
        return (plans.first { $0.isDefault } ?? plans.first)?.config
    }
    /// 小组件同步自检：哪几个组可用、钥匙串是否通
    static var syncStatus: (groups: [String], keychain: Bool) {
        (availableGroups, decode(KeychainStore.read()) != nil)
    }
}

// MARK: - 钥匙串共享（第二通道，免费 ID 签名下提高小组件免设置成功率）
//
// 主应用与小组件扩展在 entitlements 里声明共同访问组
// $(AppIdentifierPrefix)com.wangpeng.paiban。运行时不知道 Team 前缀，
// 先写一个探针条目、读回它实际所在的访问组推导前缀，再拼出共同组名。
// 读取时不指定访问组，系统会搜所有有权访问的组，能找到共同组里的条目。
// 签名剥离了该权限时写入返回 missingEntitlement，静默失败不崩。

enum KeychainStore {
    private static let service = "com.wangpeng.paiban.shared"
    private static let account = "shiftPlans.v4"
    private static let probeAccount = "probe"

    private static func baseQuery(account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    /// 推导共同访问组全名：<Team前缀>com.wangpeng.paiban
    private static func sharedAccessGroup() -> String? {
        // 先查已有条目（探针或数据）的访问组
        for acct in [probeAccount, account] {
            var q = baseQuery(account: acct)
            q[kSecReturnAttributes as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            if SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
               let attrs = item as? [String: Any],
               let group = attrs[kSecAttrAccessGroup as String] as? String,
               let dot = group.firstIndex(of: ".") {
                return String(group[...dot]) + "com.wangpeng.paiban"
            }
        }
        // 没有任何条目：写探针（默认组）再读回推导
        var add = baseQuery(account: probeAccount)
        add[kSecValueData as String] = Data([1])
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem else { return nil }
        return sharedAccessGroupAfterProbe()
    }

    private static func sharedAccessGroupAfterProbe() -> String? {
        var q = baseQuery(account: probeAccount)
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let attrs = item as? [String: Any],
              let group = attrs[kSecAttrAccessGroup as String] as? String,
              let dot = group.firstIndex(of: ".") else { return nil }
        return String(group[...dot]) + "com.wangpeng.paiban"
    }

    /// 写入方案 JSON 到共同访问组；失败静默返回 false
    @discardableResult
    static func write(_ data: Data) -> Bool {
        guard let group = sharedAccessGroup() else { return false }
        var query = baseQuery(account: account)
        query[kSecAttrAccessGroup as String] = group
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if updateStatus == errSecSuccess { return true }
        guard updateStatus == errSecItemNotFound else { return false }
        var add = query
        for (k, v) in attrs { add[k] = v }
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    /// 读取方案 JSON（不指定访问组，搜全部可访问组）；没有返回 nil
    static func read() -> Data? {
        var q = baseQuery(account: account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    static func delete() {
        SecItemDelete(baseQuery(account: account) as CFDictionary)
    }
}

@MainActor
final class ShiftStore: ObservableObject {
    @Published var plans: [ShiftPlan] { didSet { save() } }
    private let key = "shiftPlans.v4"
    private let legacyKey = "shiftConfig.v3"

    init() {
        for k in ["anchorTime", "wakeZhong", "wakeBai", "wakeYe",
                  "wakeZhongEnabled", "wakeBaiEnabled", "wakeYeEnabled"] {
            UserDefaults.standard.removeObject(forKey: k)
        }
        if let saved = SharedStore.loadPlans() {
            plans = saved
        } else if let data = UserDefaults.standard.data(forKey: legacyKey),
                  let cfg = try? JSONDecoder().decode(ShiftConfig.self, from: data),
                  cfg.isConfigured {
            // v3 已设置的班次迁移为一个默认方案，不丢数据
            var plan = ShiftPlan(name: "我的倒班", isDefault: true, config: cfg)
            let days = cfg.cycle.compactMap { cfg.shiftType(id: $0) }.map {
                DayRule(name: $0.name, alarmEnabled: $0.alarmEnabled,
                        alarmHour: $0.alarmHour, alarmMinute: $0.alarmMinute,
                        alarmDayOffset: $0.alarmDayOffset,
                        soundName: $0.soundName, soundLabel: $0.soundLabel)
            }
            plan.ruleGroups = [RuleGroup(name: "规则组1", days: days.isEmpty ? [DayRule()] : days)]
            plan.teams = [ShiftTeam(name: "我的班组")]
            plans = [plan]
        } else {
            plans = []
        }
        save() // 启动即同步一份到 App Groups，小组件马上能读
    }
    private func save() {
        if let data = try? JSONEncoder().encode(plans) {
            UserDefaults.standard.set(data, forKey: key)
            SharedStore.writeToGroups(data)
            // 第二通道：钥匙串共同访问组（失败静默，状态在「我的」页自检里看）
            if plans.isEmpty { KeychainStore.delete() }
            else { KeychainStore.write(data) }
        }
        WidgetCenter.shared.reloadAllTimelines()
    }
    var defaultPlan: ShiftPlan? { plans.first { $0.isDefault } ?? plans.first }
    /// 日历/闹钟使用的配置 = 默认方案
    var config: ShiftConfig { defaultPlan?.config ?? ShiftConfig() }

    func savePlan(_ plan: ShiftPlan) {
        var p = plan
        p.rebuildConfig()
        if p.isDefault {
            for i in plans.indices where plans[i].id != p.id { plans[i].isDefault = false }
        }
        if let i = plans.firstIndex(where: { $0.id == p.id }) {
            plans[i] = p
        } else {
            if plans.isEmpty { p.isDefault = true }
            plans.append(p)
        }
        if !plans.contains(where: { $0.isDefault }), !plans.isEmpty {
            plans[0].isDefault = true
        }
    }
    func deletePlan(id: UUID) {
        plans.removeAll { $0.id == id }
        if !plans.contains(where: { $0.isDefault }), !plans.isEmpty {
            plans[0].isDefault = true
        }
    }
    func setDefault(id: UUID) {
        for i in plans.indices { plans[i].isDefault = plans[i].id == id }
    }
    func setOverride(_ shiftID: UUID?, on date: Date) {
        guard let pid = defaultPlan?.id,
              let i = plans.firstIndex(where: { $0.id == pid }) else { return }
        let k = ShiftEngine.dayKey(date)
        if let shiftID { plans[i].config.overrides[k] = shiftID }
        else { plans[i].config.overrides.removeValue(forKey: k) }
    }
    func setMark(_ mark: DayMark?, on date: Date) {
        guard let pid = defaultPlan?.id,
              let i = plans.firstIndex(where: { $0.id == pid }) else { return }
        var marks = plans[i].config.dayMarks
        let k = ShiftEngine.dayKey(date)
        if let mark { marks[k] = mark } else { marks.removeValue(forKey: k) }
        plans[i].config.marks = marks.isEmpty ? nil : marks
    }
    func updateDefaultShift(_ shift: ShiftType) {
        guard let pid = defaultPlan?.id,
              let i = plans.firstIndex(where: { $0.id == pid }),
              let j = plans[i].config.shifts.firstIndex(where: { $0.id == shift.id }) else { return }
        plans[i].config.shifts[j] = shift
        // 同步回规则组里同名班次的闹钟时间
        for g in plans[i].ruleGroups.indices {
            for d in plans[i].ruleGroups[g].days.indices
            where plans[i].ruleGroups[g].days[d].name == shift.name {
                plans[i].ruleGroups[g].days[d].alarmEnabled = shift.alarmEnabled
                plans[i].ruleGroups[g].days[d].alarmHour = shift.alarmHour
                plans[i].ruleGroups[g].days[d].alarmMinute = shift.alarmMinute
                plans[i].ruleGroups[g].days[d].alarmDayOffset = shift.alarmDayOffset
                plans[i].ruleGroups[g].days[d].soundName = shift.soundName
                plans[i].ruleGroups[g].days[d].soundLabel = shift.soundLabel
            }
        }
    }
}

#if canImport(AlarmKit)
struct PaibanAlarmMetadata: AlarmMetadata, Codable, Hashable, Sendable {
    var shiftLabel: String
    init(shiftLabel: String) { self.shiftLabel = shiftLabel }
}
#endif

// MARK: - v4 多倒班方案（我的倒班 / 自定义排班）

struct DayRule: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String = ""
    var alarmEnabled: Bool = true
    var alarmHour: Int = 7
    var alarmMinute: Int = 0
    var alarmDayOffset: Int? = nil
    var soundName: String? = nil
    var soundLabel: String? = nil
}

struct RuleGroup: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String = ""
    var days: [DayRule] = [DayRule()]
    var applyCount: Int = 1
}

struct ShiftTeam: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String = ""
    var members: String = ""
}

struct ShiftPlan: Identifiable, Codable {
    var id: UUID = UUID()
    var name: String = ""
    var company: String = ""
    var tags: String = ""
    var isDefault: Bool = false
    /// 是否开启倒班闹钟（nil=旧数据，按开启处理）
    var alarmEnabled: Bool? = true
    var alarmsOn: Bool { alarmEnabled ?? true }
    var ruleGroups: [RuleGroup] = [RuleGroup()]
    var teams: [ShiftTeam] = [ShiftTeam()]
    var config: ShiftConfig = ShiftConfig()

    var cycleDays: Int { config.cycle.count }
    /// 重建班次与周期：同名班次合并，周期就是逐天序列本身（旧数据应用次数按 1 处理）
    mutating func rebuildConfig() {
        let palette = ["#F2994A", "#2D9CDB", "#5B5BD6", "#27AE60", "#EB5757",
                       "#9B51E0", "#00A0E9", "#F2C94C", "#56CCF2", "#BB6BD9"]
        var shifts: [ShiftType] = []
        var cycle: [UUID] = []
        for group in ruleGroups {
            do {
                for day in group.days {
                    let name = day.name.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty else { continue }
                    if let existing = shifts.first(where: { $0.name == name }) {
                        cycle.append(existing.id)
                    } else {
                        let s = ShiftType(name: name,
                                          colorHex: palette[shifts.count % palette.count],
                                          alarmEnabled: day.alarmEnabled && alarmsOn,
                                          alarmHour: day.alarmHour,
                                          alarmMinute: day.alarmMinute,
                                          alarmDayOffset: day.alarmDayOffset,
                                          soundName: day.soundName,
                                          soundLabel: day.soundLabel)
                        shifts.append(s)
                        cycle.append(s.id)
                    }
                }
            }
        }
        // 保留仍有效的单日覆盖
        let validIDs = Set(shifts.map(\.id))
        config.overrides = config.overrides.filter { validIDs.contains($0.value) }
        config.shifts = shifts
        config.cycle = cycle
    }
}
