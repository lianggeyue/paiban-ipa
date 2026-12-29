import Foundation
import BackgroundTasks
import WidgetKit

/// 后台续排：系统择机唤醒应用，把闹钟覆盖往后推、刷新小组件。
/// 注意：BGAppRefreshTask 的 earliestBeginDate 只是下限，系统不保证准时/一定唤醒
/// （受使用习惯、电量、低电量模式、后台刷新开关影响），所以它只是第二重保险，
/// 第一重是单次排足 180 天。
enum BackgroundRefresh {
    static let taskID = "com.wangpeng.paiban.refresh"

    /// 必须在应用启动完成前注册（App.init 里调用），且只注册一次
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handle(refreshTask)
        }
    }

    /// 提交下一次后台刷新请求（打开应用时和每次后台任务开始时都调用，保持链不断）
    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        // 12 小时后才允许系统唤醒；实际唤醒时间由系统决定
        request.earliestBeginDate = Date(timeIntervalSinceNow: 12 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handle(_ task: BGAppRefreshTask) {
        schedule() // 先排下一次，保证链不断
        let work = Task { @MainActor in
            let store = ShiftStore()
            let scheduler = AlarmScheduler()
            await scheduler.reschedule(config: store.config,
                                       alarmsOn: store.defaultPlan?.alarmsOn ?? true)
            WidgetCenter.shared.reloadAllTimelines()
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = {
            work.cancel()
            task.setTaskCompleted(success: false)
        }
    }
}
