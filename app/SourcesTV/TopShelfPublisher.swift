import Foundation
import TVServices

/// Writes the Home Continue Watching rail (and a fallback catalog row) into the
/// App Group so the Top Shelf extension can show them while the app is closed.
@MainActor
enum TopShelfPublisher {
    private static var pending: DispatchWorkItem?

    static func publish() {
        pending?.cancel()
        let work = DispatchWorkItem { publishNow() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private static func publishNow() {
        let profiles = ProfileStore.shared
        let core = CoreBridge.shared
        let watching = profiles.activeUsesEngineHistory ? core.continueWatching : profiles.cwItems
        let continueWatching = watching.prefix(TopShelfConfig.maxContinueWatching).compactMap(entry(from:))

        let featuredRow = core.boardRows.first { row in
            !LiveTypes.contains(row.type) && row.items.contains { TopShelfArt.catalog(background: $0.background, poster: $0.poster) != nil }
        }
        let featured = (featuredRow?.items ?? []).prefix(TopShelfConfig.maxFeatured).compactMap(entry(from:))

        let snapshot = TopShelfSnapshot(
            continueWatching: Array(continueWatching),
            featured: Array(featured),
            featuredTitle: featuredRow?.title ?? ""
        )
        guard TopShelfStore.save(snapshot) else { return }
        TVTopShelfContentProvider.topShelfContentDidChange()
    }

    private static func entry(from item: CoreCWItem) -> TopShelfEntry? {
        guard let art = TopShelfArt.backdrop(for: item.id, poster: item.poster) else { return nil }
        let resume = LastStreamStore.entry(for: item.id, profileID: ProfileStore.shared.activeID)
        var canResume = resume.flatMap { URL(string: $0.url) } != nil
        if PlaybackSettings.torrentsDisabled && resume?.torrent == true { canResume = false }
        if item.type == "series", let cwVideo = item.state.videoId, let resume, cwVideo != resume.videoId {
            canResume = false
        }
        return TopShelfEntry(
            id: item.id, type: item.type, name: item.name,
            imageURL: art.url, imageShape: art.shape,
            progress: item.progress, canResume: canResume
        )
    }

    private static func entry(from item: CoreMeta) -> TopShelfEntry? {
        guard let art = TopShelfArt.catalog(background: item.background, poster: item.poster) else { return nil }
        return TopShelfEntry(
            id: item.id, type: item.type, name: item.name,
            imageURL: art.url, imageShape: art.shape,
            progress: 0, canResume: false
        )
    }
}
