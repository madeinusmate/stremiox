import Foundation
import Combine

struct OfflineItem: Identifiable, Codable {
    let id: UUID
    let meta: PlaybackMeta
    let quality: String
    var bytes: Int64 = 0
    var expected: Int64?
    var failure: String?
    var ready = false
    var positions: [String: Double]?

    var title: String {
        guard meta.type == "series" else { return meta.name }
        guard let episode = meta.episode else { return "\(meta.name) · \(meta.videoId)" }
        return "\(meta.name) · S\(meta.season ?? 1) E\(episode)"
    }
    var size: String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
    var status: String {
        if let failure { return failure }
        if ready { return "\(quality) · \(size)" }
        if let expected, expected > 0 { return "\(Int(100 * Double(bytes) / Double(expected)))% · \(size)" }
        return bytes == 0 ? "Connecting to peers…" : "Downloading · \(size)"
    }
}

/// URLSession writes straight to disk. Throttle UI updates independently of piece arrival.
private final class TransferProgress: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let report: @Sendable (Int64, Int64) -> Void
    private var lastUpdate = Date.distantPast
    init(report: @escaping @Sendable (Int64, Int64) -> Void) { self.report = report }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard Date().timeIntervalSince(lastUpdate) > 0.5 else { return }
        lastUpdate = Date()
        report(totalBytesWritten, totalBytesExpectedToWrite)
    }
}

@MainActor
final class OfflineStore: ObservableObject {
    static let shared = OfflineStore()
    @Published private(set) var items: [OfflineItem] = []
    @Published var deletionError: String?
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var engines: [UUID: URL] = [:]
    private let directory: URL
    private let files = FileManager.default

    init(root: URL? = nil) {
        #if os(tvOS)
        let base = FileManager.SearchPathDirectory.cachesDirectory
        #else
        let base = FileManager.SearchPathDirectory.applicationSupportDirectory
        #endif
        directory = root ?? AppSupport.folder(in: base)
            .appendingPathComponent("Offline", isDirectory: true)
        let contents = (try? files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for index in contents where index.pathExtension == "json" {
            guard let data = try? Data(contentsOf: index),
                  let item = try? JSONDecoder().decode(OfflineItem.self, from: data),
                  item.ready, item.id.uuidString == index.deletingPathExtension().lastPathComponent,
                  valid(item) else { continue }
            items.append(item)
        }
        items.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        // Recover from a purge or interruption between the two atomic file operations.
        let known = Set(contents.map { $0.lastPathComponent })
        for file in contents where ["media", "json"].contains(file.pathExtension)
            && UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil
            && !known.contains(file.deletingPathExtension().lastPathComponent + (file.pathExtension == "media" ? ".json" : ".media")) {
            try? files.removeItem(at: file)
        }
    }

    func url(_ item: OfflineItem) -> URL { directory.appendingPathComponent(item.id.uuidString + ".media") }
    private func index(_ item: OfflineItem) -> URL { url(item).deletingPathExtension().appendingPathExtension("json") }
    private func valid(_ item: OfflineItem) -> Bool {
        item.bytes > 0 && (try? url(item).resourceValues(forKeys: [.fileSizeKey]).fileSize) == Int(item.bytes)
    }

    func reconcile() {
        for item in items where item.ready && !valid(item) { remove(item) }
    }

    func item(for meta: PlaybackMeta) -> OfflineItem? {
        items.first { $0.meta.videoId == meta.videoId && $0.meta.libraryId == meta.libraryId && $0.meta.type == meta.type }
    }

    func resume(_ source: URL, profile: UUID?) -> Double {
        items.first { url($0) == source }?.positions?[profile?.uuidString ?? "guest"] ?? 0
    }

    func remember(_ source: URL, profile: UUID?, position: Double, duration: Double) {
        guard source.isFileURL, duration.isFinite, duration > 0, position.isFinite, position >= 0,
              let i = items.firstIndex(where: { url($0) == source && $0.ready }) else { return }
        var saved = items[i]
        var positions = saved.positions ?? [:]
        positions[profile?.uuidString ?? "guest"] = position < duration - 10 ? position : 0
        saved.positions = positions
        try? JSONEncoder().encode(saved).write(to: index(saved), options: .atomic)
        items[i] = saved
    }

    func uses(_ hash: String) -> Bool { engines.values.contains { $0.lastPathComponent == hash.lowercased() } }

    func start(_ stream: CoreStream, meta: PlaybackMeta) {
        guard stream.isTorrent, let source = stream.playableURL, let hash = stream.infoHash?.lowercased(),
              hash.count == 40, hash.allSatisfy(\.isHexDigit), !LiveTypes.contains(meta.type) else { return }
        if let existing = item(for: meta) {
            guard existing.failure != nil else { return }
            remove(existing)
        }
        let item = OfflineItem(id: UUID(), meta: meta, quality: StreamRanking.qualityLabel(stream))
        items.insert(item, at: 0)
        let engine = source.deletingLastPathComponent()
        engines[item.id] = engine
        tasks[item.id] = Task { [self] in
            defer {
                tasks[item.id] = nil
                engines[item.id] = nil
                if !engines.values.contains(engine), playingHash != hash {
                    URLSession.shared.dataTask(with: engine.appendingPathComponent("remove")).resume()
                }
            }
            do {
                try Task.checkCancellation()
                var folder = directory
                try files.createDirectory(at: folder, withIntermediateDirectories: true)
                var flags = URLResourceValues()
                flags.isExcludedFromBackup = true
                #if !os(tvOS)
                try folder.setResourceValues(flags)
                #endif
                var create = URLRequest(url: engine.appendingPathComponent("create"), timeoutInterval: 90)
                create.httpMethod = "POST"
                create.setValue("application/json", forHTTPHeaderField: "Content-Type")
                let sources = TorrentTrackers.sources(forHash: hash, streamSources: stream.sources)
                create.httpBody = try JSONSerialization.data(withJSONObject: [
                    "torrent": ["infoHash": hash], "peerSearch": ["sources": sources, "min": 40, "max": 150]
                ])
                let (_, response) = try await URLSession.shared.data(for: create)
                guard let status = response as? HTTPURLResponse, (200..<300).contains(status.statusCode)
                else { throw URLError(.badServerResponse) }
                try Task.checkCancellation()
                let progress = TransferProgress { [weak self] bytes, expected in
                    Task { @MainActor in
                        guard let self, self.tasks[item.id] != nil,
                              let i = self.items.firstIndex(where: { $0.id == item.id }) else { return }
                        self.items[i].bytes = bytes
                        self.items[i].expected = expected
                    }
                }
                let request = URLRequest(url: source, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 180)
                let (temp, result) = try await URLSession.shared.download(for: request, delegate: progress)
                defer { try? files.removeItem(at: temp) }
                try Task.checkCancellation()
                guard let http = result as? HTTPURLResponse, http.statusCode == 200,
                      http.mimeType?.hasPrefix("text/") != true, http.mimeType != "application/json",
                      let count = try temp.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                      count > 0, result.expectedContentLength < 0 || result.expectedContentLength == count,
                      let i = items.firstIndex(where: { $0.id == item.id }) else { throw URLError(.badServerResponse) }
                var saved = item
                saved.bytes = Int64(count)
                saved.ready = true
                try files.moveItem(at: temp, to: url(saved))
                try JSONEncoder().encode(saved).write(to: index(saved), options: .atomic)
                items[i] = saved
            } catch {
                try? files.removeItem(at: url(item))
                if let i = items.firstIndex(where: { $0.id == item.id }) {
                    items[i].bytes = 0
                    items[i].failure = error.localizedDescription
                }
            }
        }
    }

    var playingHash: String?

    func remove(_ item: OfflineItem) {
        tasks[item.id]?.cancel()
        do {
            for file in [url(item), index(item)] where files.fileExists(atPath: file.path) {
                try files.removeItem(at: file)
            }
            items.removeAll { $0.id == item.id }
        } catch { deletionError = error.localizedDescription }
    }
}
