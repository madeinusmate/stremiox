import SwiftUI

struct DownloadButton: View {
    let stream: CoreStream
    let meta: PlaybackMeta
    var inToolbar = false
    @ObservedObject private var store = OfflineStore.shared

    var body: some View {
        let item = store.item(for: meta)
        let retry = item?.failure != nil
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
    }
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
                    Label("Choose the download arrow next to a torrent in All Sources to watch offline.", systemImage: "arrow.down.circle")
                        .font(Theme.Typography.body).padding(.vertical, Theme.Space.lg)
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
