import Foundation
import AlarmKit
import SwiftUI

/// Schedules real system alarms (AlarmKit, iOS 26+): ring through
/// Silent mode / Focus, app does not need to be running.
@MainActor
final class AlarmScheduler: ObservableObject {
    @Published var status: String = "尚未排闹钟"
    @Published var scheduledCount: Int = 0
    private let idsKey = "scheduledAlarmIDs"

    func reschedule(anchor: Date, wakeTimes: [ShiftKind: (Int, Int)?], daysAhead: Int = 36) async {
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
        // Cancel previously scheduled alarms from this app.
        let old = UserDefaults.standard.stringArray(forKey: idsKey) ?? []
        for s in old { if let id = UUID(uuidString: s) { try? manager.cancel(id: id) } }

        let cal = Calendar.current
        var newIDs: [String] = []
        var firstNext: Date?
        for offset in 0..<daysAhead {
            guard let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: Date())) else { continue }
            let shift = ShiftEngine.shift(on: day, anchor: anchor)
            guard let wake = wakeTimes[shift] ?? shift.defaultWake else { continue }
            var comps = cal.dateComponents([.year, .month, .day], from: day)
            comps.hour = wake.0; comps.minute = wake.1; comps.second = 0
            guard let fire = cal.date(from: comps), fire > Date().addingTimeInterval(30) else { continue }

            let title = LocalizedStringResource(stringLiteral: "\(shift.label)起床")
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
                metadata: PaibanAlarmMetadata(shiftLabel: shift.label),
                tintColor: .orange)
            let config = AlarmManager.AlarmConfiguration(
                countdownDuration: Alarm.CountdownDuration(preAlert: nil, postAlert: 9 * 60),
                schedule: .fixed(fire),
                attributes: attributes,
                stopIntent: nil,
                secondaryIntent: nil,
                sound: .default)
            let id = UUID()
            do {
                _ = try await manager.schedule(id: id, configuration: config)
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
            status = "未来 \(daysAhead) 天没有要排的闹钟"
        }
    }
}
