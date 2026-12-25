import SwiftUI

@main
struct RemoteMicWatchApp: App {
    @StateObject private var model = WatchModel()

    var body: some Scene {
        WindowGroup {
            WatchContentView().environmentObject(model)
        }
    }
}
