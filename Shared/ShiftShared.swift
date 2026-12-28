import Foundation
import SwiftUI
import Combine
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

@MainActor
final class ShiftStore: ObservableObject {
    @Published var config: ShiftConfig {
        didSet { save() }
    }
    private let key = "shiftConfig.v3"

    init() {
        // 清除旧版预设数据，避免残留
        for k in ["anchorTime", "wakeZhong", "wakeBai", "wakeYe",
                  "wakeZhongEnabled", "wakeBaiEnabled", "wakeYeEnabled"] {
            UserDefaults.standard.removeObject(forKey: k)
        }
        if let data = UserDefaults.standard.data(forKey: key),
           let cfg = try? JSONDecoder().decode(ShiftConfig.self, from: data) {
            config = cfg
        } else {
            config = ShiftConfig()
        }
    }
    private func save() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
    func setOverride(_ shiftID: UUID?, on date: Date) {
        let k = ShiftEngine.dayKey(date)
        if let shiftID { config.overrides[k] = shiftID } else { config.overrides.removeValue(forKey: k) }
    }
    func deleteShift(id: UUID) {
        config.shifts.removeAll { $0.id == id }
        config.cycle.removeAll { $0 == id }
        config.overrides = config.overrides.filter { $0.value != id }
    }
}

#if canImport(AlarmKit)
struct PaibanAlarmMetadata: AlarmMetadata, Codable, Hashable, Sendable {
    var shiftLabel: String
    init(shiftLabel: String) { self.shiftLabel = shiftLabel }
}
#endif
