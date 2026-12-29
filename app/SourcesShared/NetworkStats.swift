import Foundation

struct NetworkStats: Decodable {
    struct Wire: Decodable { let isSeeder: Bool? }
    let wires: [Wire]?
    let peers: Int?
    let swarmConnections: Int?
    let downloadSpeed: Double?
    let seeders: Int?

    static func hash(for url: URL) -> String? {
        guard url.absoluteString.hasPrefix(StremioServer.base + "/"), Int(url.lastPathComponent) != nil else { return nil }
        let hash = url.deletingLastPathComponent().lastPathComponent
        return hash.count == 40 && hash.allSatisfy(\.isHexDigit) ? hash.lowercased() : nil
    }

    static func rows(for url: URL, cacheSpeed: Double?) async -> [(String, String)] {
        if url.isFileURL { return [("Source", "Offline")] }
        guard hash(for: url) != nil else { return [("Download", rate(cacheSpeed))] }
        let endpoint = url.deletingLastPathComponent().appendingPathComponent("stats.json")
        let request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let stats = try? JSONDecoder().decode(Self.self, from: data)
        else { return [("Torrent stats", "Unavailable")] }
        // The built-in server only includes unchoked peers in wires.
        let flags = stats.wires?.compactMap(\.isSeeder)
        let active = flags?.count == stats.wires?.count ? flags?.filter { $0 }.count : nil
        return [("Download", rate(stats.downloadSpeed)),
                (stats.seeders == nil ? "Active seeds" : "Seeds", (stats.seeders ?? active).map(String.init) ?? "—"),
                ("Peers", (stats.peers ?? stats.swarmConnections).map(String.init) ?? "—")]
    }

    static func rate(_ speed: Double?) -> String {
        guard let speed, speed.isFinite, speed >= 0 else { return "—" }
        return speed >= 1_000_000 ? String(format: "%.2f MB/s", speed / 1_000_000)
            : String(format: "%.0f KB/s", speed / 1_000)
    }
}
