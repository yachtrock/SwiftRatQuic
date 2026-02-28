#if canImport(SwiftUI) && canImport(CallKit)
import SwiftUI

@main
struct ExampleApp: App {
    @StateObject private var callViewModel = CallViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(callViewModel)
        }
    }
}
#endif
