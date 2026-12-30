import Foundation
import TVServices

/// Principal class of the Top Shelf extension. tvOS launches this process while
/// iStremio is focused in the Dock; it must answer quickly from the App Group snapshot.
@objc(ContentProvider)
final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent(completionHandler: @escaping ((any TVTopShelfContent)?) -> Void) {
        let content = TopShelfContentBuilder.make()
        NSLog("[iStremioTopShelf] loadTopShelfContent items=%@", content == nil ? "fallback" : "ready")
        completionHandler(content)
    }
}

enum TopShelfContentBuilder {
    static func make() -> TVTopShelfSectionedContent? {
        guard let snapshot = TopShelfStore.load(), !snapshot.isEmpty else { return nil }

        var sections: [TVTopShelfItemCollection<TVTopShelfSectionedItem>] = []
        if let watching = section(title: "Continue Watching", entries: snapshot.continueWatching, prefix: "cw") {
            sections.append(watching)
        }
        let featuredTitle = snapshot.featuredTitle.isEmpty ? "Featured" : snapshot.featuredTitle
        if let featured = section(title: featuredTitle, entries: snapshot.featured, prefix: "featured") {
            sections.append(featured)
        }
        guard !sections.isEmpty else { return nil }
        return TVTopShelfSectionedContent(sections: sections)
    }

    private static func section(title: String, entries: [TopShelfEntry], prefix: String)
        -> TVTopShelfItemCollection<TVTopShelfSectionedItem>? {
        let items = entries.compactMap { item(from: $0, prefix: prefix) }
        guard !items.isEmpty else { return nil }
        let collection = TVTopShelfItemCollection(items: items)
        collection.title = title
        return collection
    }

    private static func item(from entry: TopShelfEntry, prefix: String) -> TVTopShelfSectionedItem? {
        guard let image = entry.imageURL, let imageURL = URL(string: image) else { return nil }
        let item = TVTopShelfSectionedItem(identifier: "\(prefix):\(entry.shelfID)")
        item.title = entry.name
        item.imageShape = entry.imageShape == "hdtv" ? .hdtv : .poster
        item.setImageURL(imageURL, for: .screenScale1x)
        item.setImageURL(imageURL, for: .screenScale2x)
        if entry.progress > 0.01 {
            item.playbackProgress = min(max(entry.progress, 0), 1)
        }
        if let display = TopShelfLink.url(id: entry.id, type: entry.type, action: .open) {
            item.displayAction = TVTopShelfAction(url: display)
        }
        let playAction: TopShelfLink.Action = entry.canResume ? .play : .open
        if let play = TopShelfLink.url(id: entry.id, type: entry.type, action: playAction) {
            item.playAction = TVTopShelfAction(url: play)
        }
        return item
    }
}
