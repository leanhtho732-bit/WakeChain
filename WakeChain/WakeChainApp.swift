import SwiftUI

@main
struct WakeChainApp: App {
    @State private var scheduler = Scheduler()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Keys.registerDefaults()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(scheduler)
        }
        .onChange(of: scenePhase) { _, phase in
            // 每次打开 App 都把接下来几天的闹钟补齐
            if phase == .active {
                scheduler.requestRearm()
            }
        }
    }
}
