import SwiftUI

struct DownloadButton: View {
    let stream: CoreStream
    let meta: PlaybackMeta
    #if os(tvOS)
    let openDownloads: () -> Void
    #else
    var inToolbar = false
    #endif
    @ObservedObject private var store = OfflineStore.shared

    var body: some View {
        let item = store.item(for: meta)
        let retry = item?.failure != nil
        #if os(tvOS)
        // Keep one focusable control as a transfer starts, fails or finishes.
        let managing = item != nil && !retry
        Button {
            if managing { openDownloads() } else { store.start(stream, meta: meta) }
        } label: {
            if let item, managing {
                Label(downloadTitle(item), systemImage: item.ready ? "checkmark.circle.fill" : "arrow.down.circle")
                    .monospacedDigit()
            } else {
                Label(retry ? "Retry" : "Download", systemImage: retry ? "arrow.clockwise.circle" : "arrow.down.circle")
            }
        }
        .actionChip()
        .accessibilityHint(managing ? "Opens Downloads" : item?.failure ?? "Save for offline viewing")
        #else
        let button = Button {
            store.start(stream, meta: meta)
        } label: {
            Image(systemName: retry ? "arrow.clockwise.circle" : item == nil ? "arrow.down.circle" :
                    item?.ready == true ? "checkmark.circle.fill" : "clock.arrow.circlepath")
                .font(.title2)
        }
        .disabled(item != nil && !retry)
        .accessibilityLabel(retry ? "Retry download" : item?.status ?? "Download for offline viewing")
        .help(retry ? "Retry download" : item?.status ?? "Download")

        if inToolbar { button } else { button.actionChip() }
        #endif
    }

    #if os(tvOS)
    private func downloadTitle(_ item: OfflineItem) -> String {
        if item.ready { return "Downloaded" }
        guard let expected = item.expected, expected > 0 else {
            return item.bytes == 0 ? "Connecting…" : "Downloading"
        }
        return "Downloading \(Int(100 * Double(item.bytes) / Double(expected)))%"
    }
    #endif
}

struct DownloadsLink: View {
    @ObservedObject private var store = OfflineStore.shared
    var body: some View {
        NavigationLink {
            DownloadsView()
        } label: {
            HStack {
                Label("Downloads", systemImage: "arrow.down.circle.fill")
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: store.items.reduce(0) { $0 + $1.bytes }, countStyle: .file))
                    .monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }
}

struct DownloadsView: View {
    @ObservedObject private var store = OfflineStore.shared
    @Environment(\.scenePhase) private var phase
    @State private var removing: OfflineItem?
    #if os(tvOS)
    @EnvironmentObject private var presenter: PlayerPresenter
    #else
    @EnvironmentObject private var account: StremioAccount
    @State private var player: iOSPlayerLaunch?
    #endif

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Space.md) {
                Text("Downloads").screenTitleStyle()
                let bytes = store.items.reduce(Int64.zero) { $0 + $1.bytes }
                Text("\(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) on this device · Shared across profiles")
                    .font(Theme.Typography.label).foregroundStyle(.secondary)
                #if os(tvOS)
                Text("Apple TV may clear downloads when it needs space.")
                    .font(Theme.Typography.body).foregroundStyle(.secondary)
                #endif
                if store.items.isEmpty {
                    #if os(tvOS)
                    // Focusable so Menu pops this page. With nothing focusable, focus falls
                    // through to the tab bar and Menu leaves the app for the Apple TV home.
                    Label("Choose Download beside a torrent in All Sources to watch offline.", systemImage: "arrow.down.circle")
                        .font(Theme.Typography.body).padding(.vertical, Theme.Space.lg)
                        .focusable()
                    #else
                    Label("Choose the download arrow next to a torrent in All Sources to watch offline.", systemImage: "arrow.down.circle")
                        .font(Theme.Typography.body).padding(.vertical, Theme.Space.lg)
                    #endif
                } else {
                    if store.items.contains(where: { !$0.ready && $0.failure == nil }) {
                        Text("Keep the app open until downloads finish.").font(Theme.Typography.label)
                    }
                    ForEach(store.items) { item in
                        HStack {
                            Button { play(item) } label: {
                                HStack(spacing: Theme.Space.sm) {
                                    Image(systemName: item.ready ? "play.circle.fill" : item.failure == nil ? "arrow.down.circle" : "exclamationmark.circle")
                                        .font(.title)
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(item.title).font(Theme.Typography.cardTitle)
                                        Text(item.status).font(Theme.Typography.label).foregroundStyle(.secondary)
                                        if !item.ready, let expected = item.expected, expected > 0, item.failure == nil {
                                            ProgressView(value: Double(item.bytes), total: Double(expected))
                                        }
                                    }
                                    Spacer()
                                }.padding(Theme.Space.md)
                            }
                            .buttonStyle(RowFocusStyle()).disabled(!item.ready)
                            Button(role: .destructive) { removing = item } label: {
                                Image(systemName: item.ready || item.failure != nil ? "trash" : "xmark.circle")
                            }
                            .actionChip()
                            .accessibilityLabel("Remove \(item.title)")
                        }
                    }
                }
            }
            .frame(maxWidth: 1080, alignment: .leading)
            .padding(Theme.Space.screenInset)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.Palette.canvas.ignoresSafeArea())
        #if os(tvOS)
        .tvMenuPopsScreen()
        #endif
        .onAppear { store.reconcile() }
        .onChange(of: phase) { _ in if phase == .active { store.reconcile() } }
        .alert("Remove download?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { item in
            Button("Remove", role: .destructive) { store.remove(item) }
            Button("Keep", role: .cancel) {}
        } message: { Text($0.title) }
        .alert("Couldn’t remove download", isPresented: Binding(get: { store.deletionError != nil }, set: { _ in store.deletionError = nil })) {
            Button("OK") {}
        } message: { Text(store.deletionError ?? "") }
        #if !os(tvOS)
        .iOSPlayerCover($player, account: account)
        #endif
    }

    private func play(_ item: OfflineItem) {
        store.reconcile()
        guard store.items.contains(where: { $0.id == item.id && $0.ready }) else { return }
        #if os(tvOS)
        presenter.request = PlaybackRequest(url: store.url(item), title: item.title, meta: item.meta)
        #else
        let resume = store.resume(store.url(item), profile: ProfileStore.shared.activeID)
        player = iOSPlayerLaunch(url: store.url(item), title: item.title, resume: resume, meta: item.meta)
        #endif
    }
}

struct MovieSourceLabel: View {
    let stream: CoreStream
    let selected: Bool

    var body: some View {
        let detail = StreamRanking.sourceDetail(stream)
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(detail.tags).font(.headline)
                    Spacer(minLength: 0)
                    if let size = detail.size {
                        Text(size).font(.subheadline.weight(.medium)).fixedSize()
                    }
                }
                if !stream.isTorrent, let name = stream.behaviorHints?.filename ?? stream.description?.split(whereSeparator: \.isNewline).first.map(String.init) ?? stream.name {
                    Text(name).lineLimit(1).truncationMode(.middle)
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if stream.isTorrent || StreamRanking.sourceLanguage(stream) != nil {
                    let seeds = StreamRanking.seederCount(stream)
                    #if os(tvOS)
                    let layout = HStackLayout(spacing: 12)
                    #else
                    let layout = ActionFlow(spacing: 12)
                    #endif
                    layout {
                        if stream.isTorrent, let site = StreamRanking.torrentSite(stream) {
                            Text(site).fontWeight(.semibold).foregroundStyle(.primary)
                        }
                        if stream.isTorrent {
                            Label("Seeds \(seeds.map(String.init) ?? "—")", systemImage: "arrow.up.circle")
                        }
                        if let language = StreamRanking.sourceLanguage(stream) {
                            Label(language, systemImage: "globe")
                        }
                    }
                    .font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            Image(systemName: stream.playableURL == nil ? "lock" : selected ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(selected ? Theme.Palette.accent : Theme.Palette.textTertiary)
                .accessibilityHidden(true)
        }
        .padding(14)
        .contentShape(Rectangle())
    }
}
