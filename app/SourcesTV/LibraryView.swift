import SwiftUI

/// Library, driven by the **stremio-core** engine (`LibraryWithFilters`): the user's saved titles with
/// type + sort filters. Auto-refreshes as the library changes (add/remove/mark watched), no reload.
struct LibraryView: View {
    @EnvironmentObject private var core: CoreBridge
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var account: StremioAccount
    @StateObject private var focusModel = FocusedItemModel()

    private var items: [CoreCWItem] { core.library?.catalog ?? [] }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Theme.Palette.canvas.ignoresSafeArea()
                if !items.isEmpty {
                    BrowseHeroBackdrop(model: focusModel, detailsBottom: 540)
                }
                VStack(spacing: Theme.Space.md) {
                    HStack(spacing: Theme.Space.md) {
                        if let library = core.library {
                            LibraryFilters(options: library.selectable)
                        }
                        Spacer()
                        NavigationLink { DownloadsView() } label: {
                            Label("Downloads", systemImage: "arrow.down.circle")
                        }
                        .actionChip()
                    }
                    .padding(.horizontal, Theme.Space.screenEdge)
                    .focusSection()

                    Group {
                        if !items.isEmpty {
                            ScrollView { grid(items) }
                                .id(core.library?.selectable.sorts.first(where: \.selected)?.request)
                        } else if !account.isSignedIn {
                            CoreEmptyState.signedOut
                        } else if let library = core.library {
                            if let type = library.selectable.types.first(where: { $0.selected && $0.type != nil }) {
                                CoreEmptyState(systemImage: "line.3.horizontal.decrease.circle",
                                               title: "No matches for “\(type.label)”",
                                               message: "Choose All to see every saved title.")
                            } else {
                                CoreEmptyState(systemImage: "books.vertical", title: "No saved titles",
                                               message: "Save titles from Discover to see them here.")
                            }
                        } else {
                            BigSpinner().frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(height: items.isEmpty && !account.isSignedIn ? nil : 390)
                }
                .padding(.top, Theme.Space.lg)
            }
        }
        .onAppear {
            if core.library?.selectable.sorts.contains(where: \.selected) != true { core.loadLibrary() }
            focusModel.seedIfEmpty(items.first?.focusedHero)
        }
        .onChange(of: items.first?.id) {
            if let first = items.first { focusModel.focus(first.focusedHero) }
        }
    }

    private func grid(_ items: [CoreCWItem]) -> some View {
        LazyVGrid(columns: browsePosterColumns, spacing: Theme.Space.xl) {
            ForEach(items) { item in
                PosterCard(title: item.name, poster: item.poster, type: item.type, id: item.id,
                           progress: item.progress > 0 ? item.progress : nil, menu: .library,
                           onFocus: { focusModel.focus(item.focusedHero) })
            }
        }
        .padding(.horizontal, Theme.Space.screenEdge).padding(.top, Theme.Space.sm)
    }
}
