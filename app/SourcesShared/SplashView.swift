import SwiftUI

/// Animated launch splash: the TV mark fades in on black, the wordmark follows,
/// then the whole thing clears. It covers the engine and embedded-server boot
/// moment, and honors Reduce Motion with a static beat instead of movement.
struct SplashView: View {
    var onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var barsIn = false
    @State private var dotIn = false
    @State private var nameIn = false
    @State private var fadingOut = false

    private var wordmark: String {
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""
        return name.localizedCaseInsensitiveContains("Lite") ? "iStremio Lite" : "iStremio"
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 36) {
                mark
                Text(wordmark)
                    .font(.system(size: 56, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .opacity(nameIn ? 1 : 0)
                    .offset(y: nameIn || reduceMotion ? 0 : 10)
            }
        }
        .opacity(fadingOut ? 0 : 1)
        .onAppear(perform: run)
    }

    private var mark: some View {
        AppMark(size: 220, dotIn: dotIn)
        .scaleEffect(barsIn ? 1 : (reduceMotion ? 1 : 0.92))
        .opacity(barsIn ? 1 : 0)
    }

    private func run() {
        if reduceMotion {
            barsIn = true; dotIn = true; nameIn = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { finish() }
            return
        }
        withAnimation(.easeOut(duration: 0.45)) { barsIn = true; dotIn = true }
        withAnimation(.easeOut(duration: 0.4).delay(0.28)) { nameIn = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { finish() }
    }

    private func finish() {
        withAnimation(.easeIn(duration: 0.3)) { fadingOut = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { onFinished() }
    }
}

/// The same black-and-white TV mark is used at launch and over the Home artwork.
struct AppMark: View {
    let size: CGFloat
    var dotIn = true

    var body: some View {
        Image("AppMark")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size * 100 / 120)
            .opacity(dotIn ? 1 : 0)
            .accessibilityHidden(true)
    }
}
