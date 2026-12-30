import Foundation

/// App ↔ Top Shelf contract. The tvOS app writes this snapshot into the shared
/// App Group container; the extension only reads it. Top Shelf has a tight time
/// budget and cannot boot stremio-core, so the file is the whole data source.
enum TopShelfConfig {
    static let snapshotFilename = "topshelf-snapshot.json"
    static let maxContinueWatching = 12
    static let maxFeatured = 12

    static var isLite: Bool {
        (Bundle.main.bundleIdentifier ?? "").contains(".lite")
    }

    static var appGroupID: String {
        isLite ? "group.com.stremiox.tv.lite" : "group.com.stremiox.tv"
    }

    static var urlScheme: String {
        isLite ? "istremiolite" : "istremio"
    }

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
    }

    static var snapshotURL: URL? {
        containerURL?.appendingPathComponent(snapshotFilename)
    }
}

struct TopShelfSnapshot: Codable, Equatable {
    var continueWatching: [TopShelfEntry]
    var featured: [TopShelfEntry]
    var featuredTitle: String

    static let empty = TopShelfSnapshot(continueWatching: [], featured: [], featuredTitle: "")

    var isEmpty: Bool { continueWatching.isEmpty && featured.isEmpty }
}

struct TopShelfEntry: Codable, Equatable, Identifiable {
    var id: String
    var type: String
    var name: String
    var imageURL: String?
    /// `hdtv` (16:9) or `poster` (2:3). Matches `TVTopShelfSectionedItem.ImageShape`.
    var imageShape: String
    var progress: Double
    var canResume: Bool

    var shelfID: String { "\(type):\(id)" }
}

enum TopShelfArt {
    /// Same metahub 16:9 art the Home Continue Watching cards use for IMDb ids.
    static func backdrop(for id: String, poster: String?) -> (url: String, shape: String)? {
        if id.hasPrefix("tt") {
            return ("https://images.metahub.space/background/big/\(id)/img", "hdtv")
        }
        if let poster, !poster.isEmpty { return (poster, "poster") }
        return nil
    }

    static func catalog(background: String?, poster: String?) -> (url: String, shape: String)? {
        if let background, !background.isEmpty { return (background, "hdtv") }
        if let poster, !poster.isEmpty { return (poster, "poster") }
        return nil
    }
}

enum TopShelfLink {
    enum Action: String {
        case open
        case play
    }

    struct Destination: Equatable {
        var id: String
        var type: String
        var action: Action
    }

    static func url(id: String, type: String, action: Action, scheme: String = TopShelfConfig.urlScheme) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "title"
        components.queryItems = [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "type", value: type),
            URLQueryItem(name: "action", value: action.rawValue),
        ]
        return components.url
    }

    static func parse(_ url: URL) -> Destination? {
        let scheme = url.scheme?.lowercased() ?? ""
        guard scheme == "istremio" || scheme == "istremiolite" else { return nil }
        guard url.host == "title" else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? {
            items.first { $0.name == name }?.value?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let id = value("id"), !id.isEmpty,
              let type = value("type"), !type.isEmpty else { return nil }
        let action = Action(rawValue: value("action") ?? "") ?? .open
        return Destination(id: id, type: type, action: action)
    }
}

enum TopShelfStore {
    static func load() -> TopShelfSnapshot? {
        guard let url = TopShelfConfig.snapshotURL,
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(TopShelfSnapshot.self, from: data)
    }

    @discardableResult
    static func save(_ snapshot: TopShelfSnapshot) -> Bool {
        guard let url = TopShelfConfig.snapshotURL else { return false }
        do {
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
