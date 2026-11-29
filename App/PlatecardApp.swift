import SwiftUI

@main
struct PlatecardApp: App {
    @State private var model = AppModel()

    init() {
        FirebaseBoot.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .task { await model.start() }
        }
    }
}
