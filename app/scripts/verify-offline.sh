#!/bin/bash
# Run on macOS. Exercise the real file store and URLSession with a loopback server.
set -eu
cd "$(dirname "$0")/../SourcesShared"
work=$(mktemp -d)
trap 'kill "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true; rm -rf "$work"' EXIT
python3 - "$work" <<'PY' &
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import sys
class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        assert self.path.endswith('/create')
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b'{}')
    def do_GET(self):
        if self.path.endswith('/stats.json'):
            data = b'{"peers":5,"wires":[{"isSeeder":true},{"isSeeder":false}],"downloadSpeed":1250000}'
        elif self.path.endswith('/2'):
            data = b'media' * 100000
        elif self.path.endswith('/remove'):
            data = b'{}'
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)
server = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
Path(sys.argv[1], 'port').write_text(str(server.server_port))
server.serve_forever()
PY
server=$!
sed -n '/^struct PlaybackMeta:/,/^}/p' StremioAccount.swift > "$work/Meta.swift"
cat > "$work/Test.swift" <<'SWIFT'
import Foundation
enum StremioServer { static let base = "http://127.0.0.1:" + CommandLine.arguments[1] }
enum PlaybackSettings { static let torrentsDisabled = false }
enum StreamRanking { static func qualityLabel(_ stream: CoreStream) -> String { "HD" } }

@main struct Test {
    @MainActor static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[2]).appendingPathComponent("library")
        let store = OfflineStore(root: root)
        let meta = PlaybackMeta(libraryId: "series", videoId: "series:1:2", type: "series",
                                name: "Example", poster: nil, season: 1, episode: 2)
        let hash = String(repeating: "a", count: 40)
        func source(_ index: Int) throws -> CoreStream {
            try JSONDecoder().decode(CoreStream.self, from: Data(#"{"infoHash":"\#(hash)","fileIdx":\#(index)}"#.utf8))
        }
        for host in ["v3-channels.strem.io", "tv.example"] {
            let data = Data(#"{"manifest":{"name":"TV","catalogs":[{"id":"top","type":"channel"}]},"transportUrl":"https://\#(host)/manifest.json"}"#.utf8)
            let addon = try JSONDecoder().decode(CoreDescriptor.self, from: data)
            precondition(addon.liveCatalogs.isEmpty == (host == "v3-channels.strem.io"))
        }
        let stream = try source(2)
        let rows = await NetworkStats.rows(for: stream.playableURL!, cacheSpeed: nil)
        precondition(rows.map(\.1) == ["1.25 MB/s", "1", "5"])
        for index in [3, 2] {
            store.start(try source(index), meta: meta)
            store.start(stream, meta: meta)
            precondition(store.items.count == 1)
            for _ in 0..<300 {
                if store.items[0].ready || store.items[0].failure != nil { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            if index == 3 { precondition(store.items[0].failure != nil) }
        }
        let saved = store.items[0]
        precondition(saved.ready && saved.bytes == 500000 && saved.title.contains("S1 E2"), saved.status)
        let profile = UUID()
        store.remember(store.url(saved), profile: profile, position: 51, duration: 300)
        let reopened = OfflineStore(root: root)
        precondition(reopened.resume(store.url(saved), profile: profile) == 51)
        precondition(reopened.resume(store.url(saved), profile: UUID()) == 0)
        precondition(reopened.item(for: meta)?.id == saved.id)
        reopened.remove(saved)
        precondition(!FileManager.default.fileExists(atPath: store.url(saved).path))
        store.reconcile()
        precondition(store.items.isEmpty)
        store.start(stream, meta: meta)
        store.remove(store.items[0])
        try await Task.sleep(for: .milliseconds(150))
        precondition(OfflineStore(root: root).items.isEmpty)
        print("Offline, live catalog and network checks passed")
    }
}
SWIFT
swiftc AppSupport.swift CoreModels.swift TorrentTrackers.swift NetworkStats.swift OfflineStore.swift "$work"/*.swift -o "$work/test"
for attempt in {1..100}; do
    if [[ -s "$work/port" ]]; then break; fi
    sleep 0.1
done
test -s "$work/port"
"$work/test" "$(cat "$work/port")" "$work"
