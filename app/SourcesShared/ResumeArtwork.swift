import SwiftUI

/// Widescreen stills distinguish in-progress titles from the portrait catalog.
struct ResumeArtwork: View {
    let background: String?
    let poster: String?
    let progress: Double
    let width: CGFloat
    let canResume: Bool
    @Environment(\.isFocused) private var focused

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        Theme.Palette.surface2
            .frame(width: width, height: width * 9 / 16)
            .overlay {
                AsyncImage(url: background.flatMap(URL.init(string:))) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        AsyncImage(url: poster.flatMap(URL.init(string:))) { fallback in
                            if let image = fallback.image { image.resizable().scaledToFill() }
                            else { Image(systemName: "film").font(.largeTitle) }
                        }
                    }
                }
            }
            .overlay(LinearGradient(colors: [.clear, .black.opacity(0.76)], startPoint: .center, endPoint: .bottom))
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: width * 0.03) {
                    if canResume {
                        Image(systemName: "play.circle.fill").font(.system(size: width * 0.105))
                            .foregroundStyle(.white).shadow(radius: 4)
                    }
                    GeometryReader { proxy in
                        Capsule().fill(.white.opacity(0.35))
                            .overlay(alignment: .leading) {
                                Capsule().fill(.white).frame(width: proxy.size.width * min(1, max(0, progress)))
                            }
                    }.frame(height: width * 0.014)
                }.padding(width * 0.05)
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(focused ? 1 : 0.14), lineWidth: focused ? 4 : 1))
            .accessibilityHidden(true)
    }
}
