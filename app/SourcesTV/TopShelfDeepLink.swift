import Foundation
import SwiftUI

/// Holds a Top Shelf URL until splash, profile picking, and any in-flight player
/// have settled, then opens the title or resumes the remembered stream.
@MainActor
final class TopShelfDeepLinkRouter: ObservableObject {
    struct DetailTarget: Identifiable, Hashable {
        let id: String
        let type: String
    }

    @Published var detail: DetailTarget?
    /// Bumped whenever a Top Shelf URL arrives so RootView can consume it even
    /// when splash and the profile picker have already finished.
    @Published private(set) var arrival = 0
    private var pending: TopShelfLink.Destination?

    func receive(_ url: URL) {
        guard let destination = TopShelfLink.parse(url) else { return }
        pending = destination
        arrival += 1
    }

    func consumeIfReady(splashDone: Bool, presenter: PlayerPresenter) {
        guard splashDone, !ProfileStore.shared.needsPicker, presenter.request == nil else { return }
        guard let destination = pending else { return }
        pending = nil
        open(destination, presenter: presenter)
    }

    private func open(_ destination: TopShelfLink.Destination, presenter: PlayerPresenter) {
        if destination.action == .play, resume(destination, presenter: presenter) { return }
        detail = DetailTarget(id: destination.id, type: destination.type)
    }

    /// Same remembered-link resume the Continue Watching rail uses. Falls back to
    /// the detail page when the link is missing, expired-looking, or for another episode.
    private func resume(_ destination: TopShelfLink.Destination, presenter: PlayerPresenter) -> Bool {
        let profiles = ProfileStore.shared
        guard let entry = LastStreamStore.entry(for: destination.id, profileID: profiles.activeID),
              let url = URL(string: entry.url) else { return false }
        if PlaybackSettings.torrentsDisabled && entry.torrent == true { return false }
        if destination.type == "series" {
            let cwVideo = (profiles.activeUsesEngineHistory
                           ? CoreBridge.shared.continueWatching
                           : profiles.cwItems)
                .first { $0.id == destination.id }?
                .state.videoId
            if let cwVideo, cwVideo != entry.videoId { return false }
        }
        presenter.request = PlaybackRequest(
            url: url, title: entry.title,
            meta: PlaybackMeta(libraryId: destination.id, videoId: entry.videoId, type: entry.type,
                               name: entry.name, poster: entry.poster,
                               season: entry.season, episode: entry.episode),
            episodes: [], sourceHint: entry.qualityText, torrent: entry.torrent ?? false,
            headers: entry.headers)
        return true
    }
}

/// Full-screen detail host for a Top Shelf "More Info" / fallback Play action.
struct TopShelfDetailCover: View {
    let target: TopShelfDeepLinkRouter.DetailTarget

    var body: some View {
        NavigationStack {
            DetailView(type: target.type, id: target.id)
        }
    }
}
