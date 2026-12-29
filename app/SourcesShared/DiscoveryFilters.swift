import Foundation

/// Add-ons own catalog queries. Apply metadata refinements only to fetched pages.
struct DiscoveryFilters: Hashable {
    enum Order: String, CaseIterable {
        case catalog = "Catalog Order", rating = "Highest Rated", newest = "Newest First"
        case oldest = "Oldest First", title = "Title A–Z"
    }
    enum Era: String, CaseIterable {
        case any = "Any Year", recent = "Last 5 Years", twenties = "2020s", tens = "2010s"
        case zeros = "2000s", nineties = "1990s", classics = "Before 1990"

        func includes(_ year: Int?, current: Int) -> Bool {
            if self == .any { return true }
            guard let year else { return false }
            switch self {
            case .any: return true
            case .recent: return (current - 4...current).contains(year)
            case .twenties: return (2020..<2030).contains(year)
            case .tens: return (2010..<2020).contains(year)
            case .zeros: return (2000..<2010).contains(year)
            case .nineties: return (1990..<2000).contains(year)
            case .classics: return year < 1990
            }
        }
    }
    var order = Order.catalog
    var era = Era.any
    var rating = 0
    var active: Bool { self != Self() }
    var summary: String {
        [era == .any ? nil : era.rawValue, rating == 0 ? nil : "IMDb ≥ \(rating)",
         order == .catalog ? nil : order.rawValue].compactMap { $0 }.joined(separator: " · ")
    }

    func apply(_ items: [CoreMeta]) -> [CoreMeta] {
        let current = Calendar(identifier: .gregorian).component(.year, from: Date())
        var seen = Set<String>()
        var matches = items.filter { seen.insert($0.id).inserted }
        guard active else { return matches }
        matches.removeAll {
            !era.includes($0.discoveryYear, current: current) || (rating > 0 && $0.discoveryRating < Double(rating))
        }
        switch order {
        case .catalog: break
        case .newest: matches.sort { ($0.discoveryYear ?? 0) > ($1.discoveryYear ?? 0) }
        case .oldest: matches.sort { ($0.discoveryYear ?? .max) < ($1.discoveryYear ?? .max) }
        case .rating: matches.sort { $0.discoveryRating > $1.discoveryRating }
        case .title: matches.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        return matches
    }
}

private extension CoreMeta {
    var discoveryYear: Int? { releaseInfo.flatMap { Int($0.prefix(4)) } }
    var discoveryRating: Double { imdbRating.flatMap(Double.init) ?? 0 }
}

/// Keep the viewport stable during pagination, but start new selections at their first title.
struct DiscoverySelection: Hashable {
    let filters: DiscoveryFilters
    let catalog: CoreRequest?
    let extras: [CoreRequest]

    init(_ options: CoreDiscoverSelectable?, _ filters: DiscoveryFilters) {
        self.filters = filters
        catalog = options?.catalogs.first(where: \.selected)?.request
        extras = options?.extra.flatMap { $0.options.filter(\.selected).map(\.request) } ?? []
    }
}
