import SwiftUI

@main
struct MP211PrintApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .environmentObject(model.printer)
                .environmentObject(model.net)
        }
    }
}
