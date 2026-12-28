import Foundation
#if canImport(AlarmKit)
import AlarmKit
#endif

enum ShiftKind: String, CaseIterable, Codable {
    case zhong = "中"
    case bai = "白"
    case ye = "夜"
    case xiu = "休"
    var label: String { rawValue + "班" }
    /// Default wake time (hour, minute); nil = no alarm.
    var defaultWake: (Int, Int)? {
        switch self {
        case .zhong: return (15, 0)
        case .bai: return (6, 40)
        case .ye: return (23, 0)
        case .xiu: return nil
        }
    }
}

enum ShiftEngine {
    /// 12-day cycle: 中中中 白白白 夜夜夜 休休休
    static let cycle: [ShiftKind] = [.zhong, .zhong, .zhong, .bai, .bai, .bai, .ye, .ye, .ye, .xiu, .xiu, .xiu]
    /// Anchor: 2026-12-26 is 中班 day 1 (so 2026-12-28 is 中班 day 3).
    static var defaultAnchor: Date {
        var c = DateComponents(); c.year = 2026; c.month = 12; c.day = 26
        return Calendar.current.date(from: c) ?? Date()
    }
    static func shift(on date: Date, anchor: Date) -> ShiftKind {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: anchor), to: cal.startOfDay(for: date)).day ?? 0
        let idx = ((days % 12) + 12) % 12
        return cycle[idx]
    }
    static func dayIndexInBlock(on date: Date, anchor: Date) -> Int {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: anchor), to: cal.startOfDay(for: date)).day ?? 0
        return (((days % 12) + 12) % 12) % 3 + 1
    }
}

#if canImport(AlarmKit)
struct PaibanAlarmMetadata: AlarmMetadata, Codable, Hashable, Sendable {
    var shiftLabel: String
    init(shiftLabel: String) { self.shiftLabel = shiftLabel }
}
#endif
