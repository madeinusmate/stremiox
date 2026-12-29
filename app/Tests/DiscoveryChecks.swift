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
        print("Discovery checks passed")
    }
}
