#if canImport(SwiftUI) && canImport(CallKit)
import SwiftUI

struct InCallView: View {
    @EnvironmentObject var viewModel: CallViewModel

    var body: some View {
        VStack(spacing: 32) {
            Spacer()

            // Call info
            VStack(spacing: 8) {
                Image(systemName: "phone.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(.green)

                Text(viewModel.handle)
                    .font(.title2)
                    .fontWeight(.semibold)

                Text(formattedDuration)
                    .font(.title3)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)

                Text(viewModel.statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            // In-call actions
            HStack(spacing: 32) {
                // Send test data
                Button {
                    Task { await viewModel.sendTestData() }
                } label: {
                    VStack {
                        Image(systemName: "paperplane.fill")
                            .font(.title2)
                        Text("Send")
                            .font(.caption)
                    }
                }
                .buttonStyle(.bordered)
            }

            // End call
            Button {
                Task { await viewModel.endCall() }
            } label: {
                Image(systemName: "phone.down.fill")
                    .font(.title)
                    .foregroundStyle(.white)
                    .frame(width: 72, height: 72)
                    .background(.red)
                    .clipShape(Circle())
            }

            Spacer()
        }
    }

    private var formattedDuration: String {
        let minutes = Int(viewModel.callDuration) / 60
        let seconds = Int(viewModel.callDuration) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
#endif
