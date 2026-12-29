import SwiftUI

/// Discover, driven by the **stremio-core** engine (`CatalogWithFilters`): pick a type, catalog, and
/// genre, see the full grid. Each chip carries the engine's own `request`, dispatched back on tap.
struct DiscoverView: View {
    @EnvironmentObject private var core: CoreBridge
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var account: StremioAccount
    @StateObject private var focusModel = FocusedItemModel()
    @State private var filters = DiscoveryFilters()
    private let columns = Array(repeating: GridItem(.fixed(kPosterWidth), spacing: Theme.Space.lg), count: 6)

    var body: some View {
        let items = filters.apply(core.discover?.items ?? [])
        return NavigationStack {
            ZStack {
                // The living backdrop: art owns the screen, details pinned above the strip. The
                // filters and grid live in the bottom strip.
                if !items.isEmpty { BrowseHeroBackdrop(model: focusModel, detailsBottom: 520) }
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Space.md) {
                        if let discover = core.discover {
                            DiscoveryControls(options: discover.selectable, filters: $filters,
                                              inset: Theme.Space.screenEdge, select: core.selectDiscover)
                            if !items.isEmpty { grid(items) }
                            DiscoveryFooter(discover: discover, empty: items.isEmpty, filters: $filters,
                                            more: core.loadDiscoverNextPage)
                        } else if account.isSignedIn {
                            BigSpinner()
                                .padding(Theme.Space.xxl).frame(maxWidth: .infinity)
                        } else {
                            CoreEmptyState.signedOut
                        }
                    }
                    .padding(.top, 42)
                    .padding(.bottom, Theme.Space.xl)
                }
                .heroBottomStrip()
            }
            .background(Theme.Palette.canvas.ignoresSafeArea())
        }
        .onAppear {
            if core.discover == nil { core.loadDiscover() }
            focusModel.seedIfEmpty(items.first?.focusedHero)
        }
        .onChange(of: items.first?.id) {
            if let first = items.first { focusModel.focus(first.focusedHero) }
        }
    }

    private func grid(_ items: [CoreMeta]) -> some View {
        LazyVGrid(columns: columns, spacing: Theme.Space.xl) {
            ForEach(items) { item in
                PosterCard(title: item.name, poster: item.poster, type: item.type, id: item.id,
                           menu: .catalog,
                           onFocus: { focusModel.focus(item.focusedHero) })
                    // Infinite scroll: load the next catalog page when focus reaches the last card
                    // (same shared engine path the touch grid uses). Fixes "next catalog not
                    // loading" on Apple TV too, not just iOS/Mac.
                    .onAppear { if !filters.active && item.id == items.last?.id { core.loadDiscoverNextPage() } }
            }
        }
        .padding(.horizontal, Theme.Space.screenEdge)
        .padding(.top, Theme.Space.sm)
    }
}
