import SwiftUI

/// Discover, driven by the **stremio-core** engine (`CatalogWithFilters`): pick a type, catalog, and
/// genre, see the full grid. Each chip carries the engine's own `request`, dispatched back on tap.
struct DiscoverView: View {
    @EnvironmentObject private var core: CoreBridge
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var account: StremioAccount
    @StateObject private var focusModel = FocusedItemModel()
    @State private var filters = DiscoveryFilters()

    var body: some View {
        let items = filters.apply(core.discover?.items ?? [])
        return NavigationStack {
            ZStack(alignment: .bottom) {
                if !items.isEmpty {
                    BrowseHeroBackdrop(model: focusModel, detailsBottom: filters.active ? 630 : 550)
                }
                if let discover = core.discover {
                    VStack(spacing: Theme.Space.sm) {
                        DiscoveryControls(options: discover.selectable, filters: $filters,
                                          inset: Theme.Space.screenEdge, select: core.selectDiscover)
                            .focusSection()
                        ScrollView {
                            VStack(spacing: Theme.Space.md) {
                                if !items.isEmpty { grid(items) }
                                DiscoveryFooter(discover: discover, empty: items.isEmpty, filters: $filters,
                                                more: core.loadDiscoverNextPage)
                            }
                            .padding(.bottom, Theme.Space.lg)
                        }
                        .frame(height: 390)
                        .id(DiscoverySelection(discover.selectable, filters))
                    }
                    .frame(maxHeight: .infinity, alignment: items.isEmpty ? .center : .bottom)
                } else if account.isSignedIn {
                    BigSpinner().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    CoreEmptyState.signedOut
                }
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
        LazyVGrid(columns: browsePosterColumns, spacing: Theme.Space.xl) {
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
