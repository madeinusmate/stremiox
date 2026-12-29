import Foundation

@main
struct DiscoveryChecks {
    static func main() throws {
        let data = Data("""
        [
          {"type":"series","name":"B","id":"1","releaseInfo":"2019–2024","links":[{"category":"imdb","name":"8.1"}]},
          {"type":"movie","name":"A","id":"2","releaseInfo":"2023","links":[{"category":"imdb","name":"7.9"}]},
          {"type":"movie","name":"C","id":"3"},
          {"type":"movie","name":"A","id":"2","releaseInfo":"2023"}
        ]
        """.utf8)
        let items = try JSONDecoder().decode([CoreMeta].self, from: data)
        var filters = DiscoveryFilters()
        func ids() -> [String] { filters.apply(items).map(\.id) }
        precondition(ids() == ["1", "2", "3"])
        filters.order = .newest
        precondition(ids() == ["2", "1", "3"])
        filters.order = .oldest
        precondition(ids() == ["1", "2", "3"])
        filters.order = .title
        precondition(ids() == ["2", "1", "3"])
        filters.order = .rating
        precondition(ids() == ["1", "2", "3"])
        filters.rating = 8
        precondition(ids() == ["1"])
        filters.era = .twenties
        precondition(ids().isEmpty)
        filters.rating = 0
        precondition(ids() == ["2"])
        precondition(DiscoveryFilters.Era.recent.includes(2022, current: 2026))
        precondition(!DiscoveryFilters.Era.recent.includes(2021, current: 2026))
        let library = try JSONDecoder().decode(CoreLibrarySelectable.self, from: Data("""
        {
          "types": [
            {"type":null,"selected":false,"request":{"type":null,"sort":"name","page":1}},
            {"type":"movie","selected":true,"request":{"type":"movie","sort":"name","page":1}}
          ],
          "sorts": [
            {"sort":"name","selected":true,"request":{"type":"movie","sort":"name","page":1}},
            {"sort":"lastwatched","selected":false,"request":{"type":"movie","sort":"lastwatched","page":1}}
          ]
        }
        """.utf8))
        precondition(library.types.first(where: \.selected)?.label == "Movie")
        precondition(library.sorts.first(where: \.selected)?.label == "Name A–Z")
        precondition(library.types[0].label == "All" && library.types[0].request.sort == "name")
        precondition(library.sorts[1].label == "Recent" && library.sorts[1].request.type == "movie")
        print("Discovery and Library checks passed")
    }
}
