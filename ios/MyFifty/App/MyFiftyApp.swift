import SwiftUI

@main
struct MyFiftyApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(model.theme.colorScheme)
                .tint(Color("AccentColor"))
        }
    }
}
