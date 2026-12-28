import Foundation
import AlarmKit
import ActivityKit
import SwiftUI

/// 按用户自建班次周期排真闹钟（AlarmKit, iOS 26.1+）
@MainActor
final class AlarmScheduler: ObservableObject {
    @Published var status: String = "尚未排闹钟"
    @Published var scheduledCount: Int = 0
    private let idsKey = "scheduledAlarmIDs"

    func reschedule(config: ShiftConfig, alarmsOn: Bool = true, daysAhead: Int = 36) async {
        if !alarmsOn {
            let old = UserDefaults.standard.stringArray(forKey: idsKey) ?? []
            for s in old { if let id = UUID(uuidString: s) { try? AlarmManager.shared.cancel(id: id) } }
            UserDefaults.standard.set([String](), forKey: idsKey)
            scheduledCount = 0
            status = "倒班闹钟已关闭，不排闹钟（在「我的→自定义排班」里开启）"
            return
        }
        guard config.isConfigured else {
            status = "还没有设置班次和周期，先到「我的」里添加"
            return
        }
        let manager = AlarmManager.shared
        do {
            let state = try await manager.requestAuthorization()
            guard state == .authorized else {
                status = "没拿到闹钟权限：去 设置→App→倒班日历 打开「闹钟」"
                return
            }
        } catch {
            status = "请求闹钟权限失败：\(error.localizedDescription)"
            return
        }
        let old = UserDefaults.standard.stringArray(forKey: idsKey) ?? []
        for s in old { if let id = UUID(uuidString: s) { try? manager.cancel(id: id) } }

        let cal = Calendar.current
        var newIDs: [String] = []
        var firstNext: Date?
        for offset in -1..<daysAhead {
            guard let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: Date())) else { continue }
            guard let shift = ShiftEngine.shift(on: day, config: config), shift.alarmEnabled else { continue }
            // 响铃日期偏移：夜班提前一天上时选「前一天」，如明天夜班今天23:00响
            guard let ringDay = cal.date(byAdding: .day, value: shift.dayOffset, to: day) else { continue }
            var comps = cal.dateComponents([.year, .month, .day], from: ringDay)
            comps.hour = shift.alarmHour; comps.minute = shift.alarmMinute; comps.second = 0
            guard let fire = cal.date(from: comps), fire > Date().addingTimeInterval(30) else { continue }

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
            } catch {
                status = "排闹钟失败：\(error.localizedDescription)"
            }
        }
        UserDefaults.standard.set(newIDs, forKey: idsKey)
        scheduledCount = newIDs.count
        if let next = firstNext {
            let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M月d日 HH:mm"
            status = "已排 \(newIDs.count) 个真闹钟，下一个 \(f.string(from: next))"
        } else if newIDs.isEmpty {
            status = "没有开启闹钟的班次"
        }
    }
}
