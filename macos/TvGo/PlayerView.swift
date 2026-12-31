import AVKit
import SwiftUI

struct NativeAVPlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = .floating
        view.showsFullScreenToggleButton = true
        view.allowsPictureInPicturePlayback = true
        view.videoGravity = .resizeAspect
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
    }
}

struct TvGoMark: View {
    var size: CGFloat = 34

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .fill(Color(red: 0.04, green: 0.06, blue: 0.13))
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.cyan.opacity(0.45), Color.purple.opacity(0.45), Color.pink.opacity(0.45)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )

            // Stylized TV frame + Play prism
            RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.cyan, .purple, .pink, .orange],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: max(2.2, size * 0.075)
                )
                .frame(width: size * 0.58, height: size * 0.48)
                .offset(x: -size * 0.05)

            Image(systemName: "play.fill")
                .font(.system(size: size * 0.34, weight: .bold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.cyan, .purple, .pink, .yellow],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .offset(x: size * 0.09)
        }
        .frame(width: size, height: size)
        .shadow(color: Color.purple.opacity(0.35), radius: 8, y: 3)
    }
}

struct IdleHeroStage: View {
    let channelCount: Int
    let countryCount: Int
    let onPlayFeatured: () -> Void

    @State private var pulse = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.04, green: 0.06, blue: 0.13),
                    Color(red: 0.07, green: 0.09, blue: 0.19)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Multicolor ambient glow inside hero
            Circle()
                .fill(Color.cyan.opacity(0.22))
                .frame(width: 240, height: 240)
                .blur(radius: 60)
                .offset(x: -180, y: -40)

            Circle()
                .fill(Color.pink.opacity(0.18))
                .frame(width: 220, height: 220)
                .blur(radius: 60)
                .offset(x: 170, y: 50)

            HStack(spacing: 32) {
                ZStack {
                    ForEach(0..<3, id: \.self) { idx in
                        Circle()
                            .stroke(
                                [Color.cyan, Color.purple, Color.pink][idx].opacity(0.35),
                                lineWidth: 1.5
                            )
                            .frame(width: CGFloat(92 + idx * 28), height: CGFloat(92 + idx * 28))
                            .scaleEffect(pulse ? 1.08 : 0.96)
                            .opacity(pulse ? 0.45 : 0.85)
                            .animation(
                                .easeInOut(duration: 2.2)
                                    .repeatForever(autoreverses: true)
                                    .delay(Double(idx) * 0.4),
                                value: pulse
                            )
                    }
                    TvGoMark(size: 76)
                }
                .frame(width: 150, height: 150)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 7, height: 7)
                        Text("\(channelCount) Live Channels · \(countryCount) Countries · Zero Ads")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.green.opacity(0.95))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.green.opacity(0.14), in: Capsule())
                    .overlay(Capsule().stroke(Color.green.opacity(0.3), lineWidth: 1))

                    Text("Watch Live TV Around the World")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)

                    Text("Every stream is live-tested and routed through TvGo Ad Shield to strip SSAI ad breaks and block trackers on Apple Silicon.")
                        .font(.callout)
                        .foregroundStyle(Color.white.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)

                    Button(action: onPlayFeatured) {
                        Label("Play Featured Channel", systemImage: "play.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(
                                LinearGradient(
                                    colors: [.cyan, .purple, .pink],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                }
                .frame(maxWidth: 440, alignment: .leading)
            }
            .padding(28)
        }
        .onAppear { pulse = true }
    }
}
