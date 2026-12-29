import Foundation
import AlarmKit
import ActivityKit
import SwiftUI

/// 按用户自建班次周期排真闹钟（AlarmKit, iOS 26.1+）
///
/// 为什么不用 AlarmKit 的重复闹钟：官方 `Alarm.Schedule.Relative.Recurrence`
/// 只有 `.never` 和 `.weekly([星期几])` 两种，只能按星期重复。
/// 倒班周期（如 12 天）不是 7 的倍数，按星期硬套会错位响铃，所以仍用
/// `.fixed(具体日期)` 单次闹钟逐个排。
///
/// 为什么排 180 天：Apple 未公布单应用闹钟数量上限，超限时 schedule 抛
/// `maximumLimitReached`。180 天按常见倒班密度约 100~180 个闹钟，留有余量；
/// 若真的撞上限，按时间从近到远排、撞上就停，状态里如实显示实际排到哪天。
/// 配合 BGAppRefreshTask 后台续排 + 打开应用续排，正常使用不会断。
@MainActor
final class AlarmScheduler: ObservableObject {
    @Published var status: String = "尚未排闹钟"
    @Published var scheduledCount: Int = 0
    private let idsKey = "scheduledAlarmIDs"
    private let fingerprintKey = "alarmConfigFingerprint"
    private let coverageKey = "alarmCoverageEnd"
    private let nextFireKey = "alarmNextFire"
    private let countKey = "alarmScheduledCount"

    /// 单次排程覆盖天数
    static let horizonDays = 180
    /// 覆盖还剩这么多天以上且配置没变时，不重复全量重排（省电、快）
    private static let keepIfCoveredDays = 120

    private func fingerprint(config: ShiftConfig, alarmsOn: Bool) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(config)) ?? Data()
        return "\(alarmsOn)-\(data.base64EncodedString())"
    }

    private func dateText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月d日"
        return f.string(from: date)
    }

    func reschedule(config: ShiftConfig, alarmsOn: Bool = true,
                    daysAhead: Int = AlarmScheduler.horizonDays) async {
        BackgroundRefresh.schedule()
        if !alarmsOn {
            let old = UserDefaults.standard.stringArray(forKey: idsKey) ?? []
            for s in old { if let id = UUID(uuidString: s) { try? AlarmManager.shared.cancel(id: id) } }
            UserDefaults.standard.set([String](), forKey: idsKey)
            UserDefaults.standard.removeObject(forKey: fingerprintKey)
            UserDefaults.standard.removeObject(forKey: coverageKey)
            scheduledCount = 0
            status = "倒班闹钟已关闭，不排闹钟（在「我的→自定义排班」里开启）"
            return
        }
        guard config.isConfigured else {
            status = "还没有设置班次和周期，先到「我的」里添加"
            return
        }

        // 配置没变且覆盖还很充足：不全量重排，直接报现有覆盖
        let fp = fingerprint(config: config, alarmsOn: alarmsOn)
        let defaults = UserDefaults.standard
        if defaults.string(forKey: fingerprintKey) == fp,
           let coverage = defaults.object(forKey: coverageKey) as? Date,
           coverage > Date().addingTimeInterval(Double(Self.keepIfCoveredDays) * 86400),
           !(defaults.stringArray(forKey: idsKey) ?? []).isEmpty {
            scheduledCount = defaults.integer(forKey: countKey)
            if let next = defaults.object(forKey: nextFireKey) as? Date, next > Date() {
                let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN")
                f.dateFormat = "M月d日 HH:mm"
                status = "已排 \(scheduledCount) 个真闹钟，已排到 \(dateText(coverage))，下一个 \(f.string(from: next))"
            } else {
                status = "已排 \(scheduledCount) 个真闹钟，已排到 \(dateText(coverage))"
            }
            return
        }

        let manager = AlarmManager.shared
        do {
            let state = try await manager.requestAuthorization()
            guard state == .authorized else {
                status = "没拿到闹钟权限：去 设置→应用→倒班日历 打开「闹钟」"
                return
            }
        } catch {
            status = "请求闹钟权限失败，请重新打开应用再试"
            return
        }
        let old = defaults.stringArray(forKey: idsKey) ?? []
        for s in old { if let id = UUID(uuidString: s) { try? manager.cancel(id: id) } }

        // 先算出全部候选闹钟并按响铃时间排序，排的时候从近到远，
        // 万一撞系统上限，保住最近的闹钟，远的等下次续排补上。
        let cal = Calendar.current
        var candidates: [(fire: Date, shift: ShiftType)] = []
        for offset in -1..<daysAhead {
            guard let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: Date())) else { continue }
            guard let shift = ShiftEngine.shift(on: day, config: config), shift.alarmEnabled else { continue }
            // 请假等标记选了当天不响：跳过这一天的闹钟（夜班前一天响也按班次日判断）
            if config.mark(on: day)?.silenceAlarm == true { continue }
            // 响铃日期偏移：夜班提前一天上时选「前一天」，如明天夜班今天23:00响
            guard let ringDay = cal.date(byAdding: .day, value: shift.dayOffset, to: day) else { continue }
            var comps = cal.dateComponents([.year, .month, .day], from: ringDay)
            comps.hour = shift.alarmHour; comps.minute = shift.alarmMinute; comps.second = 0
            guard let fire = cal.date(from: comps), fire > Date().addingTimeInterval(30) else { continue }
            candidates.append((fire, shift))
        }
        candidates.sort { $0.fire < $1.fire }

        var newIDs: [String] = []
        var firstNext: Date?
        var lastFire: Date?
        var hitLimit = false
        var failed = false
        for candidate in candidates {
            let shift = candidate.shift
            let fire = candidate.fire
            let title = LocalizedStringResource(stringLiteral: "\(shift.name)起床")
            let alert = AlarmPresentation.Alert(
                title: title,
                secondaryButton: AlarmButton(text: "稍后9分钟", textColor: .white, systemImageName: "zzz"),
                secondaryButtonBehavior: .countdown)
            let countdown = AlarmPresentation.Countdown(
                title: title,
                pauseButton: AlarmButton(text: "暂停", textColor: .orange, systemImageName: "pause.fill"))
            let paused = AlarmPresentation.Paused(
                title: title,
                resumeButton: AlarmButton(text: "继续", textColor: .green, systemImageName: "play.fill"))
            let attributes = AlarmAttributes(
                presentation: AlarmPresentation(alert: alert, countdown: countdown, paused: paused),
                metadata: PaibanAlarmMetadata(shiftLabel: shift.name),
                tintColor: shift.color)
            let cfg = AlarmManager.AlarmConfiguration(
                countdownDuration: Alarm.CountdownDuration(preAlert: nil, postAlert: 9 * 60),
                schedule: .fixed(fire),
                attributes: attributes,
                stopIntent: nil,
                secondaryIntent: nil,
                sound: shift.soundName.map { AlertConfiguration.AlertSound.named($0) } ?? .default)
            let id = UUID()
            do {
                _ = try await manager.schedule(id: id, configuration: cfg)
                newIDs.append(id.uuidString)
                if firstNext == nil { firstNext = fire }
                lastFire = fire
            } catch {
                // 撞系统上限或排程失败：停在这里，覆盖到 lastFire 为止，如实上报
                if "\(error)".contains("maximumLimit") { hitLimit = true } else { failed = true }
                break
            }
        }
        defaults.set(newIDs, forKey: idsKey)
        defaults.set(fp, forKey: fingerprintKey)
        defaults.set(newIDs.count, forKey: countKey)
        if let lastFire { defaults.set(lastFire, forKey: coverageKey) }
        if let firstNext { defaults.set(firstNext, forKey: nextFireKey) }
        scheduledCount = newIDs.count
        if let next = firstNext, let last = lastFire {
            let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M月d日 HH:mm"
            status = "已排 \(newIDs.count) 个真闹钟，已排到 \(dateText(last))，下一个 \(f.string(from: next))"
            if hitLimit {
                status += "。系统闹钟数量已达上限，只排到这一天，打开应用会自动往后续排"
            } else if failed {
                status += "。排程中途失败，只排到这一天，打开应用会自动重试续排"
            }
        } else if newIDs.isEmpty {
            status = "没有开启闹钟的班次"
        }
    }
}
