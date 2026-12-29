import SwiftUI

@main
struct PaibanApp: App {
    init() {
        // 后台续排任务必须在启动完成前注册
        BackgroundRefresh.register()
        BackgroundRefresh.schedule()
    }
    var body: some Scene {
        WindowGroup { ContentView().environment(\.locale, Locale(identifier: "zh_CN")) }
    }
}
