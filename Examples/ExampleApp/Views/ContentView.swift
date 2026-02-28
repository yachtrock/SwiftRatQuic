#if canImport(SwiftUI) && canImport(CallKit)
import SwiftUI

struct ContentView: View {
    @EnvironmentObject var viewModel: CallViewModel

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                switch viewModel.callState {
                case .active, .ringing:
                    InCallView()
                default:
                    DialerView()
                }
            }
            .navigationTitle("SwiftRatQuic")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
#endif
