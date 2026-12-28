import SwiftUI

@main
struct PaibanApp: App {
    var body: some Scene {
        WindowGroup { ContentView().environment(\.locale, Locale(identifier: "zh_CN")) }
    }
}
