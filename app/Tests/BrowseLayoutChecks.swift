// Standalone macOS SwiftUI measurement test. Run scripts/verify-browse-layout.sh.
import SwiftUI

// Deterministic inputs for the production views. No live catalogs, timers or image requests.
struct FeaturedHeroItem {
    let id = "test"
    let name = "A particularly long title that must fit across the smallest supported screens"
    let type = "series"
    let description: String? = String(repeating: "A long synopsis with multiple lines. ", count: 10)
    let backdrop: String? = nil
    let poster: String? = nil
    let logo: String? = nil
    let releaseInfo: String? = "2022–2026"
    let runtime: String? = "154 min"
    let imdbRating: String? = "9.3"
    let genres = ["Science Fiction"]
    let trailerYouTubeID: String? = "test"
}
final class FeaturedHeroModel: ObservableObject {
    let hero: FeaturedHeroItem? = FeaturedHeroItem()
    let rotationIndex = 1
    let pageCount = 5
    func selectPage(_ index: Int) {}
}
enum TrailerOpener { static func open(_ url: URL) {} }

@main struct BrowseLayoutChecks {
    @MainActor static func main() {
        let theme = ThemeManager.shared
        let priorScale = theme.textScale
        defer { theme.textScale = priorScale }
        let windows: [(CGFloat, CGFloat)] = [
            (320, 568), (375, 667), (390, 844), (430, 932), (440, 956),
            (375, 1024), (507, 1024), (744, 1133), (768, 1024), (820, 1180),
            (834, 1194), (1024, 1366), (900, 600), (1280, 820), (1920, 1080)
        ]
        var checked = 0
        for scale in [0.8, 1.0, 1.4] {
            theme.textScale = scale
            for (w, h) in windows {
                for (width, height) in [(w, h), (h, w)] {
                    let full = CGSize(width: width, height: height)
                    let contentWidth = width - (BrowseLayout.usesSidebar(full) ? BrowseLayout.sidebarWidth : 0)
                    let size = CGSize(width: contentWidth, height: height)
                    let layout = BrowseLayout(size: size)
                    let hero = FeaturedHeroView(model: FeaturedHeroModel(), onOpen: { _ in }, extendsArtwork: true)
                        .environment(\.browseLayout, layout).environmentObject(theme)
                    let actions = ActionFlow {
                        ForEach(["Watch in 1080p", "Quality", "Sources · 142", "Trailer", "Add to Library"], id: \.self) { label in
                            if label == "Watch in 1080p" {
                                Button(label) {}.primaryActionButton()
                            } else {
                                Button(label) {}.actionChip()
                            }
                        }
                    }
                    let header = measure(hero, width: contentWidth)
                    let row = measure(actions, width: contentWidth - 2 * layout.inset)
                    precondition(header.height >= layout.heroHeight - 1 && header.height.isFinite)
                    precondition(header.height <= height, "Header taller than the window at \(size)")
                    precondition(row.height > 0 && row.height.isFinite)
                    if contentWidth < 400 {
                        let unwrapped = measure(actions, width: 2000)
                        precondition(row.height > unwrapped.height, "Controls must wrap at \(size)")
                    }
                    precondition(layout.resumeWidth + 2 * layout.inset <= contentWidth)
                    checked += 1
                }
            }
        }
        print("Passed \(checked) SwiftUI layout checks")
    }

    @MainActor static func measure<V: View>(_ view: V, width: CGFloat) -> CGSize {
        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        var measured = CGSize.zero
        renderer.render { size, _ in measured = size }
        precondition(measured.width > 0 && measured.width <= width + 1, "Overflow at \(width): \(measured)")
        return measured
    }
}
