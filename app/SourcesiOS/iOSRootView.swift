import SwiftUI

struct iOSRootView: View {
    @EnvironmentObject private var core: CoreBridge
    @EnvironmentObject private var theme: ThemeManager
    private enum Tab: Int, CaseIterable {
        case home, discover, live, library, search, settings

        var title: String {
            switch self {
            case .home: return "Home"
            case .discover: return "Discover"
            case .live: return "Live TV"
            case .library: return "Library"
            case .search: return "Search"
            case .settings: return "Settings"
            }
        }

        var icon: String {
            switch self {
            case .home: return "house.fill"
            case .discover: return "safari.fill"
            case .live: return "dot.radiowaves.left.and.right"
            case .library: return "books.vertical.fill"
            case .search: return "magnifyingglass"
            case .settings: return "gearshape.fill"
            }
        }

        /// The unfilled twin of `icon`, shown when the tab is inactive so the active tab reads as
        /// filled-and-tinted against outline neighbours (#22). Symbols without a fill variant (Live's
        /// waves, Search's glass) keep their single glyph.
        var inactiveIcon: String {
            switch self {
            case .home: return "house"
            case .discover: return "safari"
            case .library: return "books.vertical"
            case .settings: return "gearshape"
            case .live, .search: return icon
            }
        }
    }

    @State private var tab: Tab = .home

    var body: some View {
        GeometryReader { window in
            #if os(iOS)
            Group {
                if #available(iOS 26, *) {
                    TabView(selection: $tab) {
                        ForEach(tabs.filter { $0 != .search }, id: \.self) { item in
                            SwiftUI.Tab(item.title, systemImage: item.inactiveIcon, value: item) {
                                page(for: item)
                            }
                        }
                        SwiftUI.Tab(value: Tab.search, role: .search) {
                            page(for: .search)
                        }
                    }
                    .tabViewSearchActivation(.searchTabSelection)
                } else {
                    TabView(selection: $tab) {
                        ForEach(tabs, id: \.self) { item in
                            page(for: item)
                                .tabItem { Label(item.title, systemImage: item.inactiveIcon) }
                                .tag(item)
                        }
                    }
                }
            }
            .environment(\.browseLayout, BrowseLayout(size: window.size, safeArea: window.safeAreaInsets))
            #else
            HStack(spacing: 0) {
                sidebar
                GeometryReader { region in
                    ZStack {
                        ForEach(tabs, id: \.self) { item in
                            page(for: item).visiblePage(tab == item)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .environment(\.browseLayout, BrowseLayout(size: region.size, safeArea: window.safeAreaInsets))
                }
            }
            #endif
        }
        .background(Theme.Palette.canvas.ignoresSafeArea())
        .tint(theme.accent)
        .onChange(of: core.hasLiveTV) { _ in if !core.hasLiveTV && tab == .live { tab = .home } }
    }

    @ViewBuilder private func page(for item: Tab) -> some View {
        switch item {
        case .home: iOSHomeView(isActive: tab == .home)
        case .discover: iOSDiscoverView()
        case .live: iOSLiveView()
        case .library: iOSLibraryView(isActive: tab == .library)
        case .search: iOSSearchView(isActive: tab == .search)
        case .settings: iOSSettingsView()
        }
    }

    private var tabs: [Tab] { Tab.allCases.filter { $0 != .live || core.hasLiveTV } }

    #if os(macOS)
    private var sidebar: some View {
        ScrollView { sidebarItems }.frame(width: BrowseLayout.sidebarWidth).background(.thinMaterial)
    }

    private var sidebarItems: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                AppMark(size: 28)
                Text("iStremio").font(.title2.weight(.semibold))
            }
            .padding(.horizontal, 14).padding(.vertical, 24)
            ForEach(tabs, id: \.rawValue) { item in
                Button { tab = item } label: {
                    Label(item.title, systemImage: tab == item ? item.icon : item.inactiveIcon)
                        .font(.body.weight(.medium)).padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.white.opacity(tab == item ? 0.15 : 0), in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab == item ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, 12).padding(.bottom, 20)
    }

    #endif
}

struct iOSHomeView: View {
    /// Only the visible tab contributes its title to the shared window.
    var isActive: Bool = true
    @EnvironmentObject private var core: CoreBridge
    @EnvironmentObject private var account: StremioAccount
    @EnvironmentObject private var theme: ThemeManager   // observe textScale so Theme.Typography repaints live
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.browseLayout) private var layout
    @State private var showSignIn = false
    @StateObject private var hero = FeaturedHeroModel()
    @State private var path: [FeaturedHeroItem] = []
    /// A Continue-Watching card's direct resume launches the player straight from Home (#11).
    @State private var player: iOSPlayerLaunch?

    private var popularRows: [CoreBoardRow] {
        ["movie", "series"].compactMap { type in
            core.boardRows.first { row in
                row.type == type && (row.title.localizedCaseInsensitiveContains("popular")
                    || row.id.hasSuffix("|top"))
            }
        }
    }

    private var continueWatchingItems: [RailItem] {
        core.continueWatching.map {
            RailItem(id: $0.id, type: $0.type, name: $0.name, poster: $0.poster, progress: $0.progress,
                     cwVideoId: $0.state.videoId)
        }
    }

    /// Seed the banner from Continue Watching and both popular catalogs.
    private var heroCandidates: [FeaturedHeroItem] {
        // A Continue-Watching entry carries only name + poster (no rating / year / genres), so a
        // CW-sourced hero is bare until the slow background HTTP enrichment lands — and when that fetch
        // is unreliable, the hero's meta row stays empty (the reported "no metadata on the backdrop").
        // If the same title is ALSO in a loaded catalog row, seed from that CoreMeta instead: it carries
        // the links-derived rating/year/genres (and a synopsis), so the hero shows its meta immediately,
        // no network round-trip. Falls back to the bare CW seed + enrichment for titles not in a catalog.
        let metaByID = Dictionary(core.boardRows.flatMap { $0.items }.map { ($0.id, $0) },
                                  uniquingKeysWith: { first, _ in first })
        var items: [FeaturedHeroItem] = core.continueWatching.prefix(3).map { cw in
            if let meta = metaByID[cw.id] { return FeaturedHeroItem.from(meta: meta) }
            return FeaturedHeroItem.from(cw: cw)
        }
        for row in popularRows {
            items += row.items.prefix(3).map(FeaturedHeroItem.from(meta:))
        }
        if items.isEmpty, let fallback = core.boardRows.first {
            return fallback.items.prefix(5).map(FeaturedHeroItem.from(meta:))
        }
        return items
    }

    var body: some View {
        NavigationStack(path: $path) {
            // The hero is the first scrolling element (an ambient billboard header), not a
            // behind-the-scroll backdrop: that keeps its Play / Trailer buttons + the tappable poster
            // cards reachable (a ScrollView layered over a hero would otherwise eat the hero's taps).
            // Its bottom fades cleanly into canvas with a small gap before the first rail (#52) — the
            // old negative-overlap tuck made the hero bleed into Continue Watching.
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ZStack(alignment: .top) {
                        FeaturedHeroView(model: hero, onOpen: { path.append($0) }, extendsArtwork: true)
                        HStack {
                            Color.white
                                .frame(width: layout.compactHeight ? 28 : 36, height: 44)
                                .mask {
                                    AppMark(size: layout.compactHeight ? 28 : 36)
                                        .luminanceToAlpha()
                                }
                                .opacity(0.6)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("iStremio Home")
                                .accessibilityAddTraits(.isHeader)
                            Spacer()
                            if !account.isSignedIn {
                                Button { showSignIn = true } label: {
                                    Image(systemName: "person.crop.circle.fill").font(.system(size: 30))
                                        .frame(width: 44, height: 44).controlGlass(in: Circle())
                                }
                                .buttonStyle(.plain).accessibilityLabel("Sign In")
                            }
                        }
                        .padding(.horizontal, layout.inset).padding(.top, layout.compactHeight ? 2 : layout.safeArea.top + 8)
                    }
                    if !continueWatchingItems.isEmpty {
                        // A CW card tap resumes the exact last-played stream straight into the player
                        // (#11), falling back to opening detail when no remembered link fits. Long-press
                        // offers the engine's "Remove from Continue Watching" (#14).
                        PosterRail(title: "Continue Watching", items: continueWatchingItems,
                                   onTap: handleContinueWatchingTap, menu: .continueWatching)
                    }
                    ForEach(popularRows) { row in
                        if !row.items.isEmpty {
                            PosterRail(title: row.type == "movie" ? "Popular Movies" : "Popular Shows",
                                       items: row.items.map {
                                           RailItem(id: $0.id, type: $0.type, name: $0.name,
                                                    poster: $0.poster, progress: 0,
                                                    background: $0.background, description: $0.description,
                                                    releaseInfo: $0.releaseInfo, imdbRating: $0.imdbRating,
                                                    genres: $0.genres)
                                       },
                                       onTap: handleTap)
                        }
                    }
                    if core.boardRows.isEmpty && core.continueWatching.isEmpty {
                        emptyState
                    }
                }
                .padding(.bottom, Theme.Space.md)
            }
            // A scroll gesture quiets the ambient hero rotation (resumes after inactivity) — the
            // billboard never yanks the page while the user is browsing (#53).
            .scrollDismissesHeroRotation(model: hero)
            .background(Theme.Palette.canvas.ignoresSafeArea())
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            .ignoresSafeArea(.container, edges: .top)
            #endif
            .sheet(isPresented: $showSignIn) { iOSSignInView() }
            .navigationDestination(for: FeaturedHeroItem.self) { item in
                iOSDetailView(id: item.id, type: item.type, title: item.name)
            }
            .iOSPlayerCover($player, account: account)
        }
        // Reseed the pool as content arrives; the model ignores no-op reseeds so rotation isn't reset
        // by routine engine re-emits.
        .onAppear {
            // Populate the board on appear (mirrors Discover/Library) so the default Cinemeta catalogs
            // fill Home even when SIGNED OUT — the landing screen shows a real backdrop hero + rails
            // instead of a bare empty state. The Sign In button stays in the toolbar. Guarded on empty
            // so a signed-in session (board already loaded at bootstrap) isn't re-fetched.
            if core.boardRows.isEmpty { core.loadBoard() }
            hero.seed(heroCandidates, reduceMotion: reduceMotion)
        }
        .onChange(of: core.revision) { _ in hero.seed(heroCandidates, reduceMotion: reduceMotion) }
        .onChange(of: reduceMotion) { value in hero.seed(heroCandidates, reduceMotion: value) }
        .onDisappear { hero.stop() }
    }

    /// Tapping a poster opens that title's detail through normal navigation — it does NOT "feature" it
    /// in the hero. The hero is a decoupled ambient billboard (#53); the only side effect of a tap is
    /// quieting its rotation for a beat.
    private func handleTap(_ item: RailItem) {
        hero.noteInteraction()
        path.append(FeaturedHeroItem.from(rail: item))
    }

    /// Continue-Watching one-tap direct resume (#11): play the exact last-played stream straight away
    /// when one is remembered for this title/episode; otherwise fall back to opening the detail page so
    /// the user picks a source. (Direct resume needs a remembered link, which the player records as it
    /// plays; the first watch from the detail page seeds it.)
    private func handleContinueWatchingTap(_ item: RailItem) {
        hero.noteInteraction()
        // Computing the resume offset may await the account, so resolve the direct-resume launch in a
        // Task; fall back to opening detail when no remembered link fits.
        Task {
            if let launch = await iOSDirectResume(for: item, core: core, account: account) {
                player = launch
            } else {
                path.append(FeaturedHeroItem.from(rail: item))
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        // Route through the shared compat empty state for one consistent layout (#44). Signed-out gets
        // a primary Sign In action and signed-in shows loading while catalogs hydrate.
        if account.isSignedIn {
            ContentUnavailableViewCompat(title: "Loading your catalogs…", systemImage: "popcorn",
                message: "Your add-ons' rows fill in as the engine hydrates.")
                .frame(minHeight: 420)
        } else {
            ContentUnavailableViewCompat(title: "Sign in to get started", systemImage: "person.crop.circle",
                message: "Sign in to load your add-ons and library.",
                cta: (title: "Sign In", action: { showSignIn = true }))
                .frame(minHeight: 420)
        }
    }
}

struct iOSLibraryView: View {
    var isActive: Bool = true
    @EnvironmentObject private var core: CoreBridge
    @Environment(\.browseLayout) private var layout
    @State private var path: [FeaturedHeroItem] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if let library = core.library {
                        filters(library.selectable)
                    }
                    if let library = core.library, !library.catalog.isEmpty {
                        PosterGrid(items: library.catalog.map {
                            RailItem(id: $0.id, type: $0.type, name: $0.name, poster: $0.poster, progress: $0.progress)
                        }, onTap: { path.append(.from(rail: $0)) }, menu: .library)
                    } else {
                        ContentUnavailableViewCompat(title: "No saved titles", systemImage: "books.vertical",
                            message: "Save titles from Discover to see them here.")
                            .frame(maxWidth: .infinity, minHeight: 320)
                    }
                }
                .padding(.bottom, Theme.Space.md)
            }
            .background(Theme.Palette.canvas.ignoresSafeArea())
            .browseTitle("Library", isActive: isActive)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink { DownloadsView() } label: {
                        Label("Downloads", systemImage: "arrow.down.circle")
                    }
                }
            }
            .navigationDestination(for: FeaturedHeroItem.self) { item in
                iOSDetailView(id: item.id, type: item.type, title: item.name)
            }
            .onAppear {
                // The engine can publish an uninitialized, empty Library before its first load.
                if core.library?.selectable.sorts.contains(where: \.selected) != true { core.loadLibrary() }
            }
        }
    }

    private func filters(_ options: CoreLibrarySelectable) -> some View {
        let type = options.types.first(where: \.selected)?.label ?? "All"
        let sort = options.sorts.first(where: \.selected)?.label ?? "Sort"
        return HStack(spacing: 8) {
            if !options.types.isEmpty {
                Menu {
                    ForEach(options.types) { item in
                        choice(item.label, item.selected, item.request)
                    }
                } label: { BrowsePill(type, highlighted: true) }
                .accessibilityLabel("Type, \(type)")
            }
            Spacer(minLength: 0)
            if !options.sorts.isEmpty {
                Menu {
                    ForEach(options.sorts) { item in
                        choice(item.label, item.selected, item.request)
                    }
                } label: { BrowsePill(sort, icon: "arrow.up.arrow.down") }
                .accessibilityLabel("Sort by, \(sort)")
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .padding(.horizontal, layout.inset).padding(.top, 8)
    }

    private func choice(_ title: String, _ selected: Bool, _ request: CoreLibraryRequest) -> some View {
        Button { if !selected { core.selectLibrary(request) } } label: {
            if selected { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }
}

/// Search across every installed add-on, on the engine (debounced). Mirrors the tvOS `SearchView`:
/// results are grouped into Movies / Series / Other rail sections (#16) rather than one flat grid, a
/// "Play a Link" action lives in the toolbar (the touch/Mac `OpenLinkView`), search suggestions
/// feed `.searchSuggestions`, and the empty / "No results" state is gated at ≥2 characters (the
/// engine's `CoreBridge.search` hard-gates at 2 chars, so a single-char query would otherwise read as
/// a misleading empty state).
struct iOSSearchView: View {
    /// Only the visible tab contributes its title to the shared window.
    var isActive: Bool = true
    @EnvironmentObject private var core: CoreBridge
    @EnvironmentObject private var account: StremioAccount   // passed to the lifted paste-a-link player
    @EnvironmentObject private var theme: ThemeManager   // observe textScale so Theme.Typography repaints live
    @State private var query = ""
    @State private var searchTask: Task<Void, Never>?
    @State private var searchDebouncePending = false
    @State private var path: [FeaturedHeroItem] = []
    @State private var showOpenLink = false
    @State private var pastedPlayer: iOSPlayerLaunch?   // paste-a-link player, presented from here (not the sheet)
    @State private var pendingLaunch: iOSPlayerLaunch?  // staged while the link sheet dismisses, presented in onDismiss
    @AppStorage(PlaybackSettings.Key.directLinksOnly) private var directLinksOnly = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                // LazyVStack: greedy on width so result rails / the link button can't push the column
                // past the viewport and clip both edges (systemic fix S1).
                LazyVStack(alignment: .leading, spacing: Theme.Space.lg) {
                    results
                }
                .padding(.vertical, Theme.Space.md)
            }
            .background(Theme.Palette.canvas.ignoresSafeArea())
            .browseTitle("Search", isActive: isActive)
            .toolbar {
                if isActive {
                    ToolbarItem(placement: .primaryAction) {
                        Button { showOpenLink = true } label: {
                            Label("Play a Link", systemImage: "link")
                        }
                        .help(directLinksOnly ? "Play a direct link" : "Play a link or magnet")
                    }
                }
            }
            .navigationDestination(for: FeaturedHeroItem.self) { item in
                iOSDetailView(id: item.id, type: item.type, title: item.name)
            }
            .titleSearch(text: $query)
            .searchSuggestions {
                ForEach(suggestionTitles, id: \.self) { title in
                    Text(title).searchCompletion(title)
                }
            }
            .onSubmit(of: .search) {
                searchTask?.cancel()
                searchDebouncePending = false
                core.suggestSearch(query)
                core.search(query)
            }
            .onAppear {
                core.loadSearchSuggestions()
                if searchDebouncePending { scheduleSearch(query) }
            }
            .onChange(of: query) { value in scheduleSearch(value) }   // iOS 16 single-param onChange
            .onDisappear { searchTask?.cancel() }
            .sheet(isPresented: $showOpenLink, onDismiss: {
                // Present the player only AFTER the link sheet has fully dismissed. On macOS a still-open
                // sheet draws over the window-root player; on iOS presenting mid-dismiss silently drops the
                // cover. Driving it from onDismiss (not a timed delay) is race-free across devices/OS.
                if let launch = pendingLaunch {
                    pendingLaunch = nil
                    pastedPlayer = launch
                }
            }) {
                iOSOpenLinkView { launch in
                    pendingLaunch = launch
                    showOpenLink = false   // triggers onDismiss above, which presents the player
                }
            }
            // Present the paste-a-link player HERE (the Search tab is not a sheet) so the macOS root player
            // fills the window cleanly. On iOS this is a fullScreenCover; on macOS it hoists to MacPlayerHost.
            .iOSPlayerCover($pastedPlayer, account: account)
        }
    }

    /// Below ≥2 chars the engine never searches, so the page reads as "start typing"; once the query
    /// is long enough it groups the results into rail sections, falling back to a loading / no-results
    /// line. Gating at ≥2 chars stops a single-char query showing a misleading "No results".
    @ViewBuilder private var results: some View {
        if !hasSearchQuery {
            if let row = core.boardRows.first(where: { !$0.items.isEmpty && $0.type == "movie" }) {
                Text(row.title).font(Theme.Typography.sectionTitle).padding(.horizontal, Theme.Space.md)
                PosterGrid(items: row.items.prefix(15).map {
                    RailItem(id: $0.id, type: $0.type, name: $0.name, poster: $0.poster,
                             progress: 0, background: $0.background)
                }, onTap: { path.append(FeaturedHeroItem.from(rail: $0)) }, menu: .catalog)
            } else {
                ContentUnavailableViewCompat(title: "Find a title", systemImage: "magnifyingglass",
                    message: "Search movies and series across your add-ons.").frame(minHeight: 240)
            }
        } else if core.searchResults.isEmpty {
            ContentUnavailableViewCompat(
                title: isWaitingForCurrentQuery ? "Searching…" : "No results",
                systemImage: "magnifyingglass",
                message: isWaitingForCurrentQuery ? "" : "Nothing matched what you typed.")
                .frame(minHeight: 360)
        } else {
            // Search has no hero; cards tap straight through to detail and long-press offers the
            // catalog actions (#14).
            VStack(alignment: .leading, spacing: Theme.Space.lg) {
                ForEach(resultSections, id: \.title) { section in
                    PosterRail(title: section.title,
                               items: section.items.map {
                                   RailItem(id: $0.id, type: $0.type, name: $0.name, poster: $0.poster, progress: 0)
                               },
                               onTap: { path.append(FeaturedHeroItem.from(rail: $0)) },
                               menu: .catalog)
                }
            }
        }
    }

    /// Group results into Movies / Series / Other, dropping empty sections — the tvOS `resultSections`.
    private var resultSections: [(title: String, items: [CoreMeta])] {
        let movies = core.searchResults.filter { $0.type == "movie" }
        let series = core.searchResults.filter { $0.type == "series" }
        let other = core.searchResults.filter { $0.type != "series" && $0.type != "movie" }
        return [("Movies", movies), ("Series", series), ("Other", other)].filter { !$0.items.isEmpty }
    }

    /// Autocomplete titles for `.searchSuggestions`, from the engine's LocalSearch index plus any
    /// loaded result / Continue-Watching / board titles that substring-match — the tvOS approach.
    private var suggestionTitles: [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var seen = Set<String>()

        let coreSuggestions = core.searchSuggestions.map(\.name).filter { title in
            guard title.caseInsensitiveCompare(trimmed) != .orderedSame else { return false }
            return seen.insert(title).inserted
        }
        let localTitles = core.searchResults.map(\.name)
            + core.continueWatching.map(\.name)
            + core.boardRows.flatMap { $0.items.map(\.name) }
        let localMatches = localTitles.filter { title in
            guard title.caseInsensitiveCompare(trimmed) != .orderedSame else { return false }
            guard title.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive]) != nil else {
                return false
            }
            return seen.insert(title).inserted
        }
        return Array((coreSuggestions + localMatches).prefix(10))
    }

    private var hasSearchQuery: Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
    }

    private var isWaitingForCurrentQuery: Bool {
        hasSearchQuery && (searchDebouncePending || core.searchIsLoading)
    }

    private func scheduleSearch(_ value: String) {
        searchTask?.cancel()
        let q = value.trimmingCharacters(in: .whitespaces)
        searchDebouncePending = q.count >= 2
        guard !q.isEmpty else { searchDebouncePending = false; core.search(""); return }
        searchTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            core.suggestSearch(q)
            core.search(q)
            searchDebouncePending = false
        }
    }
}

struct iOSDiscoverView: View {
    @EnvironmentObject private var core: CoreBridge
    @EnvironmentObject private var account: StremioAccount
    @Environment(\.browseLayout) private var layout
    @State private var path: [FeaturedHeroItem] = []
    @State private var filters = DiscoveryFilters()

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                if let discover = core.discover {
                    DiscoveryControls(options: discover.selectable, filters: $filters,
                                      inset: layout.inset, select: core.selectDiscover)
                    DiscoverDeck(discover: discover, filters: $filters, items: filters.apply(discover.items)) {
                        path.append(.from(meta: $0))
                    }
                    .id(DiscoverySelection(discover.selectable, filters))
                    .padding(.horizontal, layout.inset)
                } else if account.isSignedIn {
                    ProgressView()
                } else {
                    ContentUnavailableViewCompat(title: "Discover", systemImage: "safari",
                        message: "Sign in to browse your add-ons' catalogs.")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.Palette.canvas.ignoresSafeArea())
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .navigationDestination(for: FeaturedHeroItem.self) { item in
                iOSDetailView(id: item.id, type: item.type, title: item.name)
            }
            .onAppear { if core.discover == nil { core.loadDiscover() } }
        }
    }
}

private struct DiscoverDeck: View {
    let discover: CoreDiscover
    @Binding var filters: DiscoveryFilters
    let items: [CoreMeta]
    let open: (CoreMeta) -> Void
    @EnvironmentObject private var core: CoreBridge
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var seen: Set<String> = []
    @State private var offset: CGFloat = 0
    @State private var leaving = false

    var body: some View {
        // Keep sorting off the drag path. Look ahead just far enough to prefetch the next page.
        let remaining = Array(items.lazy.filter { !seen.contains($0.id) }.prefix(4))
        GeometryReader { proxy in
            let width = max(1, min(proxy.size.width, 520))
            if let current = remaining.first {
                VStack(spacing: 16) {
                    ZStack {
                        ForEach(remaining.prefix(2).reversed()) { item in
                            let front = item.id == current.id
                            card(item, front: front)
                                .scaleEffect(front || reduceMotion ? 1 : 0.94 + min(abs(offset) / width, 1) * 0.06, anchor: .bottom)
                                .rotationEffect(.degrees(front && !reduceMotion ? Double(offset / width) * 10 : 0))
                                .offset(x: front && !reduceMotion ? offset : 0, y: front ? 0 : 8)
                                .opacity(front && reduceMotion && leaving ? 0 : 1)
                                .accessibilityHidden(!front)
                                .allowsHitTesting(front)
                        }
                    }
                    .contentShape(Rectangle())
                    .overlay {
                        // Keep the action legible even when the card is mostly offscreen.
                        swipeFeedback(width: width)
                    }
                    .gesture(swipe(current, width: width))
                    .onTapGesture { open(current) }
                    .accessibilityAction { open(current) }
                    HStack(spacing: 14) {
                        Button { dismiss(current, save: false, width: width) } label: {
                            Label("Skip", systemImage: "xmark").frame(maxWidth: .infinity, minHeight: 48)
                                .controlGlass(in: Capsule())
                        }
                        Button { dismiss(current, save: true, width: width) } label: {
                            Label("Add to Library", systemImage: "plus")
                                .lineLimit(1).minimumScaleFactor(0.75)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .foregroundStyle(.black).controlGlass(in: Capsule(), tint: .white)
                        }.accessibilityHint("Adds to Library")
                    }
                    .font(.headline).buttonStyle(.plain)
                }
                .padding(.vertical, 8)
                .frame(width: width, height: proxy.size.height)
                .frame(maxWidth: .infinity)
                .allowsHitTesting(!leaving)
                .task(id: current.id) {
                    if remaining.count <= 3 && !filters.active { core.loadDiscoverNextPage() }
                }
            } else {
                VStack(spacing: 14) {
                    if !items.isEmpty && discover.catalog.last?.content?.isLoading != true {
                        Text("You’ve seen all loaded titles").font(.headline)
                        Button("Start Over") { seen.removeAll() }.actionChip()
                    }
                    DiscoveryFooter(discover: discover, empty: items.isEmpty, filters: $filters,
                                    more: core.loadDiscoverNextPage)
                    if !items.isEmpty && !filters.active && discover.selectable.nextPage != nil
                        && discover.catalog.last?.content?.isLoading != true {
                        Button("Load More Titles") { core.loadDiscoverNextPage() }.actionChip()
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .clipped()
    }

    private func card(_ item: CoreMeta, front: Bool) -> some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > proxy.size.height
            let art = wide ? item.background ?? item.poster : item.poster ?? item.background
            Theme.Palette.surface1
                .overlay {
                    AsyncImage(url: art.flatMap(URL.init(string:))) { phase in
                        phase.image?.resizable().scaledToFill()
                    }
                }
                .clipped()
                .overlay {
                    LinearGradient(colors: [.clear, .black.opacity(0.12), .black.opacity(0.97)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.name).font(.title.bold()).lineLimit(2).minimumScaleFactor(0.7)
                        HStack(spacing: 10) {
                            if let rating = item.imdbRating {
                                Label(rating, systemImage: "star.fill").foregroundStyle(.yellow)
                            }
                            Text([item.releaseInfo, item.genres?.prefix(2).joined(separator: " · ")]
                                .compactMap { $0 }.joined(separator: " · "))
                        }.font(.subheadline.weight(.semibold)).lineLimit(1)
                        if proxy.size.height > 380, let description = item.description {
                            Text(description).font(.subheadline).foregroundStyle(.white.opacity(0.85)).lineLimit(3)
                        }
                    }
                    .foregroundStyle(.white).padding(20)
                }
                .overlay {
                    if front {
                        swipeColor.opacity(0.38 * swipeProgress(width: proxy.size.width))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Tap for details, swipe left to skip or right to add to Library")
        .contextMenu {
            Button("Mark Watched") { core.setCatalogWatched(metaId: item.id, true) }
            Button("Mark Unwatched") { core.setCatalogWatched(metaId: item.id, false) }
        }
    }

    private var swipeColor: Color { offset > 0 ? .mint : .red }

    private func swipeProgress(width: CGFloat) -> Double {
        min(1, abs(offset) / max(1, width * 0.28))
    }

    @ViewBuilder private func swipeFeedback(width: CGFloat) -> some View {
        if offset != 0 {
            let adding = offset > 0
            let progress = swipeProgress(width: width)
            Label(adding ? "Add to Library" : "Skip", systemImage: adding ? "plus.circle.fill" : "xmark.circle.fill")
                .font(.title2.bold())
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 22).padding(.vertical, 16)
                .background(.black.opacity(0.88), in: Capsule())
                .overlay { Capsule().strokeBorder(swipeColor, lineWidth: 3) }
                .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
                .scaleEffect(reduceMotion ? 1 : 0.9 + 0.1 * progress)
                .opacity(min(1, progress * 3))
                .transition(.opacity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func swipe(_ item: CoreMeta, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard !leaving else { return }
                offset = abs(value.translation.width) > abs(value.translation.height) ? value.translation.width : 0
            }
            .onEnded { value in
                let dx = value.translation.width
                let projected = value.predictedEndTranslation.width
                if abs(dx) > abs(value.translation.height),
                   abs(dx) > width * 0.28 || (abs(projected) > width * 0.55 && dx * projected > 0) {
                    dismiss(item, save: dx > 0, width: width)
                } else {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) { offset = 0 }
                }
            }
    }

    private func dismiss(_ item: CoreMeta, save: Bool, width: CGFloat) {
        guard !leaving else { return }
        if save { core.addToLibrary(metaId: item.id) }
        withAnimation(.easeOut(duration: 0.2)) {
            leaving = true
            offset = width * (save ? 1.3 : -1.3)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            seen.insert(item.id)
            leaving = false
            offset = 0
        }
    }
}

/// One catalog row's tappable poster. Beyond the poster + progress the card needs, it carries the
/// catalog preview fields (`background`, `description`, `releaseInfo`, `imdbRating`, `genres`) so the
/// detail route opened on tap arrives with rich seed data — they're present on `CoreMeta` but were
/// previously dropped at the `.map`. Continue Watching / Library entries lack a `background`, so the
/// hero derives 16:9 art from metahub-by-IMDB-id (see `FeaturedHeroItem.from`).
struct RailItem: Identifiable {
    let id: String
    let type: String
    let name: String
    let poster: String?
    let progress: Double
    var background: String? = nil
    var description: String? = nil
    var releaseInfo: String? = nil
    var imdbRating: String? = nil
    var genres: [String]? = nil
    /// The Continue-Watching entry's in-progress video id (`state.video_id`), carried so a
    /// direct resume can confirm the remembered link still matches the episode the engine
    /// is parked on (mirrors the tvOS `directResume` series guard). Nil for catalog/library cards.
    var cwVideoId: String? = nil
}

// MARK: - Poster context menu (#14, ported from tvOS PosterCard.menuItems)

/// Which long-press (context) menu a `PosterCardiOS` shows, mirroring the tvOS `PosterMenu`.
/// `.continueWatching` offers a dismiss; `.catalog` offers add-to-library plus mark watched /
/// unwatched; `.library` swaps add for remove-from-library; `.none` attaches no menu at all. The
/// actions fire straight at the engine (`CoreBridge.shared`); Continue Watching and the catalogs
/// both refresh on their own when the engine re-emits the affected fields.
enum iOSPosterMenu { case none, continueWatching, catalog, library }

// MARK: - Direct resume + paste-a-link playback (#11 / #16, the iOS player launch path)

/// A resolved stream ready to hand to `PlayerScreen`, the value the iOS browse screens pass into
/// `iOSPlayerCover`. Mirrors `iOSDetailView.PlayerLaunch` so the launch path is identical: the same
/// native `PlayerScreen` over the same `platformFullScreenCover`, with progress saved through the
/// account just like the detail page. Used by Continue-Watching direct resume and the paste-a-link
/// flow (both reach playback WITHOUT routing through the detail page / re-resolving sources).
struct iOSPlayerLaunch: Identifiable {
    let id = UUID()
    let url: URL
    let title: String
    var headers: [String: String]? = nil
    var resume: Double = 0
    /// nil for a paste-a-link play (no library item to record progress against).
    var meta: PlaybackMeta? = nil
    /// Quality signature + torrent flag of the launching stream, re-recorded into LastStreamStore on
    /// playback start so a CW resume refreshes its memory. Carried from the remembered entry on a CW
    /// direct-resume; nil for paste-a-link (which has no `meta`, so nothing is recorded anyway).
    var qualityText: String? = nil
    var isTorrent: Bool = false
}

extension View {
    /// Present `PlayerScreen` for an `iOSPlayerLaunch` over the browse screen, saving progress to
    /// the account (the same wiring `iOSDetailView` uses) when the launch carries a `PlaybackMeta`.
    @ViewBuilder func iOSPlayerCover(_ launch: Binding<iOSPlayerLaunch?>,
                                     account: StremioAccount) -> some View {
        platformFullScreenPlayerCover(item: launch) { item in
            let save: (Double, Double) -> Void = { [account] position, duration in
                guard let meta = item.meta else { return }
                if item.url.isFileURL {
                    OfflineStore.shared.remember(item.url, profile: ProfileStore.shared.activeID,
                                                 position: position, duration: duration)
                } else {
                    Task { [weak account] in
                        await account?.saveProgress(for: meta, positionSeconds: position, durationSeconds: duration)
                    }
                }
            }
            PlayerScreen(
                url: item.url, title: item.title, headers: item.headers, resumeSeconds: item.resume,
                recordMeta: item.meta, recordQualityText: item.qualityText, recordIsTorrent: item.isTorrent,
                onProgress: save, onSeek: save,
                onClose: { launch.wrappedValue = nil }
            )
        }
    }
}

/// Resume the EXACT link a Continue-Watching title last played, straight into the player, instead of
/// routing through the detail page and re-resolving sources — the touch/Mac twin of the tvOS
/// `CoreContinueWatchingRow.directResume`. Returns nil (caller then opens detail) when no remembered
/// link fits: never played on this device, the link is a torrent while torrents are disabled, or the
/// engine moved the series on to a different episode than the one we remembered.
@MainActor
private func iOSDirectResume(for item: RailItem, core: CoreBridge,
                             account: StremioAccount) async -> iOSPlayerLaunch? {
    guard let entry = LastStreamStore.entry(for: item.id, profileID: ProfileStore.shared.activeID),
          let url = URL(string: entry.url) else { return nil }
    if PlaybackSettings.torrentsDisabled && entry.torrent == true { return nil }
    if item.type == "series", let cwVideo = item.cwVideoId, cwVideo != entry.videoId { return nil }
    let meta = PlaybackMeta(libraryId: item.id, videoId: entry.videoId, type: entry.type,
                            name: entry.name, poster: entry.poster,
                            season: entry.season, episode: entry.episode)
    // Resume where the user left off, not 0:00 (#11). The iOS PlayerScreen seeks ONLY to the passed
    // `resume`, so the offset must be computed here — mirroring iOSDetailView.resume(_:):
    // the engine's own offset for engine-history profiles, else the account/overlay offset.
    let resume: Double
    if let engine = core.engineResumeSeconds(for: meta) {
        resume = engine
    } else {
        resume = await account.resumeOffset(for: meta)
    }
    return iOSPlayerLaunch(url: url, title: entry.title, headers: entry.headers,
                           resume: resume, meta: meta,
                           qualityText: entry.qualityText, isTorrent: entry.torrent ?? false)
}

/// Stremio's "paste a link" feature on touch / Mac (#16) — the twin of the tvOS `OpenLinkView`. Plays
/// a direct video URL or a magnet: magnets ride the embedded torrent engine (the `/create` call blocks
/// until the torrent's metadata arrives, then the largest video file plays). The tvOS `OpenLinkView`
/// and its `LinkOpener` live in the tvOS-only target (they depend on `PlayerPresenter`), so this brings
/// its own small parse/resolve built on the shared `TorrentTrackers` + `StremioServer`, and launches
/// the same native `PlayerScreen` the rest of the iOS app uses.
private struct iOSOpenLinkView: View {
    /// Hand the ready-to-play launch to the PARENT (the Search tab), which dismisses this sheet and then
    /// presents the player. On macOS the player is hoisted to the window root (MacPlayerHost); presenting
    /// it from inside this still-open sheet drew the sheet ON TOP of the video. Launching from the parent
    /// (not a sheet) lets the root player fill the window with nothing above it.
    let onPlay: (iOSPlayerLaunch) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var working = false
    @State private var status: String?
    @State private var resolveTask: Task<Void, Never>?   // in-flight magnet resolution; cancelled if the sheet closes
    @AppStorage(PlaybackSettings.Key.directLinksOnly) private var directLinksOnly = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.lg) {
            Text("Play a link")
                .font(Theme.Typography.sectionTitle)
                .foregroundStyle(Theme.Palette.textPrimary)
            Text(directLinksOnly
                 ? "A direct video URL (mp4, mkv, m3u8 and friends), a debrid or usenet link your service resolved to http(s)."
                 : "A direct video URL (mp4, mkv, m3u8 and friends), a debrid or usenet link your service resolved to http(s), or a magnet link.")
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.textSecondary)
            TextField(directLinksOnly ? "https://..." : "https://...  or  magnet:?xt=...", text: $input)
                .font(Theme.Typography.body)
                .disableAutocorrection(true)
                .textFieldStyle(.roundedBorder)
            HStack(spacing: Theme.Space.md) {
                Button(working ? "Working…" : "Play") { play() }
                    .primaryActionButton()
                    .disabled(working || input.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Cancel") { resolveTask?.cancel(); dismiss() }
                    .actionChip()
            }
            if let status {
                Text(status)
                    .font(Theme.Typography.label)
                    .foregroundStyle(working ? Theme.Palette.textSecondary : Theme.Palette.danger)
            }
            Spacer()
        }
        .padding(Theme.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.Palette.canvas.ignoresSafeArea())
        // Closing the sheet mid-resolve must stop the magnet fetch — otherwise it would fire onPlay and
        // present the player after the user already backed out.
        .onDisappear { resolveTask?.cancel() }
    }

    private func play() {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("magnet:") {
            guard !PlaybackSettings.torrentsDisabled else {
                status = "Torrenting is disabled. Use a direct or debrid http(s) link."
                return
            }
            guard let magnet = OpenLinkMagnet.parse(text) else {
                status = "That magnet link has no usable info hash."
                return
            }
            playMagnet(magnet)
            return
        }
        // A bare host or path with no scheme is almost always meant as https.
        if !text.contains("://"), text.contains(".") { text = "https://" + text }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            status = directLinksOnly
                ? "Not a playable link. Paste a direct http(s) stream link (debrid and usenet links count)."
                : "Not a playable link. Paste a direct http(s) stream link (debrid and usenet links count) or a magnet."
            return
        }
        let title = url.lastPathComponent.isEmpty ? (url.host ?? "Stream") : url.lastPathComponent
        onPlay(iOSPlayerLaunch(url: url, title: title))
    }

    private func playMagnet(_ magnet: OpenLinkMagnet.Magnet) {
        working = true
        status = "Fetching torrent info… this can take up to a minute"
        resolveTask = Task { @MainActor in
            defer { working = false }
            guard let pick = await OpenLinkMagnet.resolve(magnet) else {
                if !Task.isCancelled {
                    status = "Could not fetch the torrent. No reachable peers, or a dead magnet."
                }
                return
            }
            guard !Task.isCancelled else { return }   // sheet closed mid-resolve → don't present the player
            onPlay(iOSPlayerLaunch(url: pick.url, title: magnet.name ?? pick.fileName))
        }
    }
}

/// Magnet parsing + resolution for the iOS `iOSOpenLinkView`, ported from the tvOS-only `LinkOpener`
/// (which can't be shared because it lives in the tvOS target). Builds on the shared `TorrentTrackers`
/// + `StremioServer`, both compiled into the iOS target.
private enum OpenLinkMagnet {
    struct Magnet { let infoHash: String; let name: String?; let trackers: [String] }

    static func parse(_ text: String) -> Magnet? {
        guard let comps = URLComponents(string: text), comps.scheme?.lowercased() == "magnet" else { return nil }
        var hash: String?
        var name: String?
        var trackers: [String] = []
        for item in comps.queryItems ?? [] {
            switch item.name.lowercased() {
            case "xt":
                guard let value = item.value, value.lowercased().hasPrefix("urn:btih:") else { break }
                let raw = String(value.dropFirst("urn:btih:".count))
                if raw.count == 40, raw.allSatisfy(\.isHexDigit) {
                    hash = raw.lowercased()
                } else if raw.count == 32 {
                    hash = base32ToHex(raw)
                }
            case "dn": name = item.value
            case "tr": if let t = item.value, !t.isEmpty { trackers.append("tracker:\(t)") }
            default: break
            }
        }
        guard let hash else { return nil }
        return Magnet(infoHash: hash, name: name, trackers: trackers)
    }

    /// Ask the embedded engine for the torrent; the create call returns once metadata is in (it needs
    /// at least one peer), with the file list, then pick the biggest video file.
    static func resolve(_ magnet: Magnet) async -> (url: URL, fileName: String)? {
        guard !PlaybackSettings.torrentsDisabled else { return nil }
        let sources = TorrentTrackers.sources(forHash: magnet.infoHash, streamSources: nil,
                                              addonTrackers: magnet.trackers)
        guard let createURL = URL(string: "\(StremioServer.base)/\(magnet.infoHash)/create") else { return nil }
        var request = URLRequest(url: createURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 75
        let payload: [String: Any] = [
            "torrent": ["infoHash": magnet.infoHash],
            "peerSearch": ["sources": sources, "min": 40, "max": 150],
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        struct CreateResponse: Decodable {
            struct File: Decodable { let name: String?; let length: Double? }
            let files: [File]?
        }
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let response = try? JSONDecoder().decode(CreateResponse.self, from: data),
              let files = response.files, !files.isEmpty else { return nil }
        let videoExtensions: Set<String> = ["mp4", "mkv", "avi", "mov", "m4v", "ts", "webm", "wmv", "mpg", "mpeg"]
        let indexed = Array(files.enumerated())
        let videos = indexed.filter { entry in
            let ext = (entry.element.name ?? "").split(separator: ".").last.map { String($0).lowercased() } ?? ""
            return videoExtensions.contains(ext)
        }
        guard let best = (videos.isEmpty ? indexed : videos).max(by: { ($0.element.length ?? 0) < ($1.element.length ?? 0) }),
              let url = URL(string: "\(StremioServer.base)/\(magnet.infoHash)/\(best.offset)") else { return nil }
        return (url, best.element.name ?? "Torrent")
    }

    /// RFC 4648 base32 (the older magnet info-hash encoding) to lowercase hex.
    private static func base32ToHex(_ raw: String) -> String? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var bits = 0, value = 0
        var bytes: [UInt8] = []
        for ch in raw.uppercased() {
            guard let idx = alphabet.firstIndex(of: ch) else { return nil }
            value = (value << 5) | idx
            bits += 5
            if bits >= 8 {
                bytes.append(UInt8((value >> (bits - 8)) & 0xFF))
                bits -= 8
            }
        }
        guard bytes.count == 20 else { return nil }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

/// A poster grid (Library, Search, Discover) of tappable cards. Cards are `Button`s wired to an
/// `onTap(item)` router (instead of pushing a `NavigationLink` directly), so the SCREEN decides what a
/// tap means — across all three surfaces it now opens the title's detail (the hero is a decoupled
/// ambient billboard, #53), so there is no featured ring here.
///
/// Centering (#47): the adaptive columns are CENTER-aligned and the grid is constrained to the same
/// row width that gives even, balanced columns — a `.leading`-aligned adaptive grid bunched cards to
/// the left and left a ragged right gutter, which read as "left-aligned". Centering the columns and
/// the trailing remainder keeps the grid even across the width at every breakpoint (iPhone → Mac).
private struct PosterGrid: View {
    let items: [RailItem]
    let onTap: (RailItem) -> Void
    /// Which long-press context menu each card shows on this surface (#14). `.none` for surfaces
    /// where no engine action applies.
    var menu: iOSPosterMenu = .none
    @EnvironmentObject private var theme: ThemeManager   // observe textScale so Theme.Typography repaints live
    @Environment(\.browseLayout) private var layout
    private var columns: [GridItem] { [GridItem(.adaptive(minimum: layout.gridMinimum), spacing: 12)] }
    var body: some View {
        LazyVGrid(columns: columns, alignment: .center, spacing: Theme.Space.md) {
            ForEach(items) { item in
                Button { onTap(item) } label: {
                    PosterCardiOS(id: item.id, name: item.name, poster: item.poster,
                                  progress: item.progress, menu: menu)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.name)
                .accessibilityHint("Opens details")
                .accessibilityValue(item.progress > 0 ? "\(Int(item.progress * 100)) percent watched" : "")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, layout.inset)
    }
}

private struct PosterRail: View {
    @Environment(\.browseLayout) private var layout
    let title: String
    let items: [RailItem]
    let onTap: (RailItem) -> Void
    /// Which long-press context menu each card shows on this surface (#14).
    var menu: iOSPosterMenu = .none
    @EnvironmentObject private var theme: ThemeManager   // observe textScale so Theme.Typography repaints live
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            Text(title).font(Theme.Typography.sectionTitle).foregroundStyle(Theme.Palette.textPrimary)
                .padding(.horizontal, layout.inset)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: Theme.Space.sm) {
                    ForEach(items) { item in
                        Button { onTap(item) } label: {
                            if menu == .continueWatching {
                                VStack(alignment: .leading, spacing: 8) {
                                    ResumeArtwork(background: FeaturedHeroItem.from(rail: item).backdrop,
                                                  poster: item.poster, progress: item.progress, width: layout.resumeWidth,
                                                  canResume: LastStreamStore.entry(for: item.id, profileID: ProfileStore.shared.activeID) != nil)
                                    Text(item.name).font(Theme.Typography.cardTitle).lineLimit(1)
                                        .frame(width: layout.resumeWidth, alignment: .leading)
                                }
                                .modifier(PosterContextMenu(id: item.id, menu: menu))
                            } else {
                                PosterCardiOS(id: item.id, name: item.name, poster: item.poster,
                                              progress: item.progress, menu: menu)
                                    .frame(width: layout.posterWidth)
                            }
                        }
                        .buttonStyle(CardFocusStyle(scale: 1.025))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(item.name)
                        .accessibilityHint("Opens details")
                        .accessibilityValue(item.progress > 0 ? "\(Int(item.progress * 100)) percent watched" : "")
                    }
                }
                .padding(.horizontal, layout.inset)
            }
        }
    }
}

private struct PosterCardiOS: View {
    let id: String
    let name: String
    let poster: String?
    let progress: Double
    /// Which long-press menu to attach (#14). `.none` attaches none.
    var menu: iOSPosterMenu = .none
    @EnvironmentObject private var theme: ThemeManager   // observe textScale so Theme.Typography repaints live
    var body: some View {
        card.modifier(PosterContextMenu(id: id, menu: menu))
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 6) {
            let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            Theme.Palette.surface1
                .aspectRatio(2 / 3, contentMode: .fit)
                .overlay {
                    AsyncImage(url: poster.flatMap(URL.init(string:))) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                        else { Image(systemName: "film").font(.title).foregroundStyle(.secondary) }
                    }
                }
                .overlay(alignment: .bottom) {
                    if progress > 0.01 {
                        ProgressView(value: min(progress, 1)).tint(.white).padding(8)
                    }
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(.white.opacity(0.12)))
            Text(name)
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.Palette.textSecondary)
                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The long-press (`.contextMenu`) actions for a poster, ported from the tvOS `PosterCard.menuItems`.
/// Actions fire straight at the engine (`CoreBridge.shared`), exactly like tvOS; the affected rails
/// (Continue Watching / Library / catalog) refresh on their own when the engine re-emits the changed
/// fields. Only the actions that apply to the card's surface are shown. `.none` attaches no menu, so
/// a plain card on a hero-driven rail keeps its tap-only behaviour.
private struct PosterContextMenu: ViewModifier {
    let id: String
    let menu: iOSPosterMenu

    func body(content: Content) -> some View {
        if menu == .none {
            content
        } else {
            content.contextMenu { items }
        }
    }

    @ViewBuilder private var items: some View {
        switch menu {
        case .none:
            EmptyView()
        case .continueWatching:
            Button(role: .destructive) {
                CoreBridge.shared.removeFromLibrary(id: id)
            } label: {
                Label("Remove from Continue Watching", systemImage: "minus.circle")
            }
        case .catalog:
            Button {
                CoreBridge.shared.addToLibrary(metaId: id)
            } label: {
                Label("Add to Library", systemImage: "plus.circle")
            }
            Button {
                CoreBridge.shared.setCatalogWatched(metaId: id, true)
            } label: {
                Label("Mark as Watched", systemImage: "checkmark.circle")
            }
            Button {
                CoreBridge.shared.setCatalogWatched(metaId: id, false)
            } label: {
                Label("Mark as Unwatched", systemImage: "circle")
            }
        case .library:
            Button {
                CoreBridge.shared.setLibraryItemWatched(id: id, true)
            } label: {
                Label("Mark as Watched", systemImage: "checkmark.circle")
            }
            Button {
                CoreBridge.shared.setLibraryItemWatched(id: id, false)
            } label: {
                Label("Mark as Unwatched", systemImage: "circle")
            }
            Button(role: .destructive) {
                CoreBridge.shared.removeFromLibrary(id: id)
            } label: {
                Label("Remove from Library", systemImage: "trash")
            }
        }
    }
}

// MARK: - Browse-screen chrome helpers (#46 wordmark, #53 scroll quiets the ambient hero)

extension View {
    fileprivate func visiblePage(_ visible: Bool) -> some View {
        opacity(visible ? 1 : 0).allowsHitTesting(visible).accessibilityHidden(!visible)
    }

    @ViewBuilder fileprivate func titleSearch(text: Binding<String>) -> some View {
        #if os(iOS)
        if #available(iOS 26, *) {
            searchable(text: text, prompt: "Movies or series")
                .searchPresentationToolbarBehavior(.avoidHidingContent)
        } else {
            searchable(text: text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Movies or series")
        }
        #else
        searchable(text: text, prompt: "Movies or series")
        #endif
    }

    func browseTitle(_ pageTitle: String, isActive: Bool = true) -> some View {
        navigationTitle(isActive ? pageTitle : "")
            .navigationBarTitleDisplayModeInlineCompat()
    }

    /// A scroll/drag on a browse screen quiets the ambient hero rotation; the model resumes it after a
    /// spell of inactivity (#53). Implemented as a non-blocking `simultaneousGesture` so it observes
    /// the drag without intercepting the ScrollView's own scrolling.
    func scrollDismissesHeroRotation(model: FeaturedHeroModel) -> some View {
        simultaneousGesture(
            DragGesture(minimumDistance: 8)
                .onChanged { _ in model.noteInteraction() }
        )
    }

    /// `.navigationBarTitleDisplayMode(.inline)` is unavailable on macOS; no-op there.
    @ViewBuilder fileprivate func navigationBarTitleDisplayModeInlineCompat() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

/// Cross-version empty state (ContentUnavailableView is iOS 17+; the deployment target is 16). An
/// optional `cta` adds a primary action button below the message so empty states across the browse
/// screens share one layout + button treatment (#44).
struct ContentUnavailableViewCompat: View {
    let title: String; let systemImage: String; let message: String
    /// Optional call to action: the button title plus its tap handler. nil = no button (the default).
    var cta: (title: String, action: () -> Void)? = nil
    @EnvironmentObject private var theme: ThemeManager   // observe textScale so Theme.Typography repaints live
    var body: some View {
        VStack(spacing: Theme.Space.md) {
            Image(systemName: systemImage).font(.system(size: 48)).foregroundStyle(Theme.Palette.textTertiary)
            Text(title).font(Theme.Typography.sectionTitle).foregroundStyle(Theme.Palette.textPrimary)
            Text(message).font(Theme.Typography.body).foregroundStyle(Theme.Palette.textSecondary)
                .multilineTextAlignment(.center)
            if let cta {
                Button(cta.title, action: cta.action).primaryActionButton()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, Theme.Space.xl)
        .background(Theme.Palette.canvas.ignoresSafeArea())
    }
}
