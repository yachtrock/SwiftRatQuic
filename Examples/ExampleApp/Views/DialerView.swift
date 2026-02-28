#if canImport(SwiftUI) && canImport(CallKit)
import SwiftUI

struct DialerView: View {
    @EnvironmentObject var viewModel: CallViewModel

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            // Status
            VStack(spacing: 8) {
                statusBadge
                Text(viewModel.statusMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            // Configuration fields
            VStack(spacing: 12) {
                HStack {
                    TextField("Host", text: $viewModel.host)
                        .textFieldStyle(.roundedBorder)
                    TextField("Port", text: $viewModel.port)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                        .keyboardType(.numberPad)
                }

                TextField("Handle", text: $viewModel.handle)
                    .textFieldStyle(.roundedBorder)
            }
            .padding(.horizontal)

            // Action buttons
            VStack(spacing: 12) {
                // Prewarm button
                if !viewModel.isPrewarmed {
                    Button {
                        Task { await viewModel.prewarm() }
                    } label: {
                        Label("Prewarm", systemImage: "flame")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                // Connect + Start as separate actions
                HStack(spacing: 12) {
                    Button {
                        Task { await viewModel.connect() }
                    } label: {
                        Label("Connect", systemImage: "network")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isConnecting)

                    Button {
                        Task { await viewModel.startCall() }
                    } label: {
                        Label("Start Call", systemImage: "phone.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                }

                // Quick call (connect + start in one tap)
                Button {
                    Task {
                        await viewModel.startCall()
                    }
                } label: {
                    Label("Quick Call (Connect & Start)", systemImage: "phone.arrow.up.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.green)
            }
            .padding(.horizontal)

            Spacer()
        }
    }

    private var isConnecting: Bool {
        viewModel.callState == .connecting
    }

    @ViewBuilder
    private var statusBadge: some View {
        let (text, color) = statusInfo
        Text(text)
            .font(.caption)
            .fontWeight(.medium)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    private var statusInfo: (String, Color) {
        switch viewModel.callState {
        case .idle: return ("Idle", .secondary)
        case .connecting: return ("Connecting...", .orange)
        case .connected: return ("Connected", .blue)
        case .ended: return ("Ended", .secondary)
        case .failed(let msg): return ("Failed: \(msg)", .red)
        default: return ("\(viewModel.callState)", .secondary)
        }
    }
}
#endif
