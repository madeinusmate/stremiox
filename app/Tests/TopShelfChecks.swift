import Foundation

@main
struct TopShelfChecks {
    static func main() throws {
        let snapshot = TopShelfSnapshot(
            continueWatching: [
                TopShelfEntry(id: "tt0944947", type: "series", name: "Game of Thrones",
                              imageURL: "https://images.metahub.space/background/big/tt0944947/img",
                              imageShape: "hdtv", progress: 0.42, canResume: true)
            ],
            featured: [
                TopShelfEntry(id: "tt0111161", type: "movie", name: "The Shawshank Redemption",
                              imageURL: "https://example.com/poster.jpg",
                              imageShape: "poster", progress: 0, canResume: false)
            ],
            featuredTitle: "Popular"
        )
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(TopShelfSnapshot.self, from: data)
        precondition(decoded == snapshot)
        precondition(!decoded.isEmpty)
        precondition(TopShelfSnapshot.empty.isEmpty)

        let art = TopShelfArt.backdrop(for: "tt0944947", poster: "https://example.com/p.jpg")
        precondition(art?.shape == "hdtv")
        precondition(art?.url.contains("tt0944947") == true)
        let posterOnly = TopShelfArt.backdrop(for: "kitsu:1", poster: "https://example.com/p.jpg")
        precondition(posterOnly?.shape == "poster")
        precondition(TopShelfArt.catalog(background: "https://example.com/bg.jpg", poster: nil)?.shape == "hdtv")

        let play = TopShelfLink.url(id: "tt0944947", type: "series", action: .play, scheme: "istremio")!
        let parsed = TopShelfLink.parse(play)
        precondition(parsed == TopShelfLink.Destination(id: "tt0944947", type: "series", action: .play))

        let open = TopShelfLink.url(id: "kitsu:42", type: "series", action: .open, scheme: "istremiolite")!
        precondition(TopShelfLink.parse(open)?.id == "kitsu:42")
        precondition(TopShelfLink.parse(URL(string: "https://example.com")!) == nil)
        precondition(TopShelfLink.parse(URL(string: "istremio://other?id=1&type=movie")!) == nil)
    }
}
