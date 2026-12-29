import SwiftUI

struct FeaturedHeroView: View {
    @ObservedObject var model: FeaturedHeroModel
    let onOpen: (FeaturedHeroItem) -> Void
    var extendsArtwork = false
    @Environment(\.browseLayout) private var layout
    @EnvironmentObject private var theme: ThemeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var alignment: HorizontalAlignment { layout.centered ? .center : .leading }

    var body: some View {
        if let hero = model.hero {
            VStack(alignment: alignment, spacing: layout.compactHeight ? 6 : 10) {
                Spacer(minLength: layout.compactHeight ? 40 : 100)
                title(hero)
                facts(hero)
                if !layout.compactHeight, let description = hero.description, !description.isEmpty {
                    Text(description)
                        .font(Theme.Typography.body)
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(2).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 490, alignment: layout.centered ? .center : .leading)
                }
                actions(hero).padding(.top, layout.compactHeight ? 0 : 6)
                if model.pageCount > 1 { pages }
            }
            .multilineTextAlignment(layout.centered ? .center : .leading)
            .padding(.horizontal, layout.inset)
            .padding(.bottom, model.pageCount > 1 ? 0 : 20)
            .frame(maxWidth: .infinity, minHeight: layout.heroHeight + (extendsArtwork ? layout.safeArea.top : 0),
                   alignment: layout.centered ? .bottom : .bottomLeading)
            // In landscape the native tab bar floats over the bottom of the artwork.
            .padding(.bottom, layout.compactHeight && extendsArtwork ? layout.compactTabClearance : 0)
            .background {
                artwork(hero)
                    .padding(.leading, extendsArtwork ? -layout.safeArea.leading : 0)
                    .padding(.trailing, extendsArtwork ? -layout.safeArea.trailing : 0)
            }
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
                let dx = drag.translation.width
                guard abs(dx) > abs(drag.translation.height), model.pageCount > 1 else { return }
                model.selectPage((model.rotationIndex + (dx < 0 ? 1 : -1) + model.pageCount) % model.pageCount)
            })
            .animation(reduceMotion ? nil : .easeOut(duration: 0.32), value: hero.id)
        }
    }

    private func artwork(_ hero: FeaturedHeroItem) -> some View {
        GeometryReader { geo in
            ZStack {
                Theme.Palette.surface1
                AsyncImage(url: hero.backdrop.flatMap(URL.init(string:))) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else {
                        AsyncImage(url: hero.poster.flatMap(URL.init(string:))) { fallback in
                            fallback.image?.resizable().scaledToFill()
                        }
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .overlay {
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.46), location: 0),
                    .init(color: .clear, location: 0.24),
                    .init(color: .black.opacity(0.18), location: 0.42),
                    .init(color: .black.opacity(0.77), location: 0.75),
                    .init(color: Theme.Palette.canvas, location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
            .overlay {
                if !layout.centered {
                    LinearGradient(colors: [.black.opacity(0.82), .clear], startPoint: .leading, endPoint: .trailing)
                }
            }
        }
        .id(hero.id).transition(reduceMotion ? .identity : .opacity)
        .accessibilityHidden(true)
    }

    private func title(_ hero: FeaturedHeroItem) -> some View {
        AsyncImage(url: hero.logo.flatMap(URL.init(string:))) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
                    .frame(maxWidth: layout.centered ? 286 : 350, maxHeight: layout.compactHeight ? 65 : 105,
                           alignment: layout.centered ? .bottom : .bottomLeading)
                    .accessibilityLabel(hero.name)
            } else {
                Text(hero.name).font(layout.compactHeight ? .title.bold() : Theme.Typography.hero)
                    .tracking(-1).lineLimit(2).minimumScaleFactor(0.62)
                    .frame(maxWidth: 520, alignment: layout.centered ? .center : .leading)
            }
        }
        .shadow(color: .black.opacity(0.6), radius: 8, y: 3)
        .accessibilityAddTraits(.isHeader)
    }

    private func facts(_ hero: FeaturedHeroItem) -> some View {
        let details = [hero.type == "series" ? "Series" : hero.type.capitalized,
                       hero.genres.first, hero.releaseInfo, hero.runtime].compactMap { $0 }
        return HStack(spacing: 8) {
            Text(details.joined(separator: " · ")).lineLimit(1).minimumScaleFactor(0.82)
            if let rating = hero.imdbRating, !rating.isEmpty {
                Label(rating, systemImage: "star.fill").fixedSize()
            }
        }
        .font(Theme.Typography.label).foregroundStyle(.white.opacity(0.94))
        .accessibilityElement(children: .combine)
    }

    private func actions(_ hero: FeaturedHeroItem) -> some View {
        HStack(spacing: 10) {
            Button { onOpen(hero) } label: {
                Label("More Info", systemImage: "info.circle.fill")
                    .font(.body.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(minWidth: 112)
            }
            .primaryActionButton(tint: .white, ink: .black)
            if let id = hero.trailerYouTubeID, let url = URL(string: "https://www.youtube.com/watch?v=\(id)") {
                Button { TrailerOpener.open(url) } label: {
                    Image(systemName: "play.rectangle.fill").font(.title3)
                        .frame(width: 46, height: 46)
                        .controlGlass(in: Circle())
                }.buttonStyle(.plain).accessibilityLabel("Play trailer")
            }
        }
    }

    private var pages: some View {
        HStack(spacing: 0) {
            ForEach(0..<model.pageCount, id: \.self) { page in
                let selected = model.rotationIndex == page
                Button { model.selectPage(page) } label: {
                    Capsule().fill(.white.opacity(selected ? 1 : 0.44))
                        .frame(width: selected ? 17 : 6, height: 6)
                        .frame(width: 24, height: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Featured title \(page + 1) of \(model.pageCount)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}
