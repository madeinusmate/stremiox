import SwiftUI

struct DiscoveryControls: View {
    let options: CoreDiscoverSelectable
    @Binding var filters: DiscoveryFilters
    let inset: CGFloat
    let select: (CoreRequest) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Menu {
                        Picker("Sort By", selection: $filters.order) {
                            ForEach(DiscoveryFilters.Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.menu)
                        Picker("Release Year", selection: $filters.era) {
                            ForEach(DiscoveryFilters.Era.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.menu)
                        Picker("IMDb Rating", selection: $filters.rating) {
                            Text("Any Rating").tag(0)
                            ForEach(5...9, id: \.self) { Text("\($0) and up").tag($0) }
                        }.pickerStyle(.menu)
                        if filters.active { Button("Clear Refinements") { filters = .init() } }
                    } label: {
                        BrowsePill("", icon: "slider.horizontal.3", highlighted: filters.active)
                    }
                    .accessibilityLabel("Sort and filter")
                    if !options.types.isEmpty {
                        let type = options.types.first(where: \.selected)?.type ?? "Type"
                        Menu {
                            ForEach(options.types) { item in
                                choice(typeName(item.type), item.selected, item.request)
                            }
                        } label: { BrowsePill(typeName(type), highlighted: true) }
                        .accessibilityLabel("Type, \(typeName(type))")
                    }
                    if !options.catalogs.isEmpty {
                        let title = options.catalogs.first(where: \.selected)?.catalog ?? "Catalog"
                        Menu {
                            ForEach(options.catalogs, id: \.request) { item in
                                choice(item.catalog, item.selected, item.request)
                            }
                        } label: { BrowsePill(title) }
                        .accessibilityLabel("Catalog, \(title)")
                    }
                    ForEach(options.extra.filter { !$0.options.isEmpty }, id: \.name) { extra in
                        let name = extra.name.replacingOccurrences(of: "_", with: " ").capitalized
                        let value = extra.options.first(where: \.selected)?.value
                        Menu {
                            ForEach(extra.options) { item in
                                choice(item.label, item.selected, item.request)
                            }
                        } label: { BrowsePill(value ?? (name == "Genre" ? "Genres" : name), highlighted: value != nil) }
                        .accessibilityLabel("\(name), \(value ?? "All")")
                    }
                }
                #if !os(tvOS)
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize(horizontal: true, vertical: false)
                #endif
                .padding(.horizontal, inset)
                .padding(.vertical, 8)
            }
            if filters.active {
                HStack {
                    Text("\(filters.summary) · Loaded titles").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear") { filters = .init() }
                }.padding(.horizontal, inset)
            }
        }
    }

    private func typeName(_ type: String) -> String { type == "movie" ? "Movies" : type.capitalized }

    private func choice(_ title: String, _ selected: Bool, _ request: CoreRequest) -> some View {
        Button { if !selected { select(request) } } label: {
            if selected { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }
}

struct BrowsePill: View {
    let title: String
    let icon: String?
    let highlighted: Bool

    init(_ title: String, icon: String? = nil, highlighted: Bool = false) {
        self.title = title
        self.icon = icon
        self.highlighted = highlighted
    }

    var body: some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon) }
            if !title.isEmpty {
                Text(title).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption.bold())
            }
        }
        #if !os(tvOS)
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, title.isEmpty ? 12 : 14)
        .frame(minHeight: 40)
        .foregroundStyle(highlighted ? Color.black : .white)
        .controlGlass(in: Capsule(), tint: highlighted ? .white : nil)
        .frame(minHeight: 44)
        #endif
    }
}

struct DiscoveryFooter: View {
    let discover: CoreDiscover
    let empty: Bool
    @Binding var filters: DiscoveryFilters
    let more: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            if discover.catalog.last?.content?.isLoading == true {
                ProgressView()
            } else {
                if empty {
                    Text(filters.active ? "No matches in loaded titles" : "No titles available")
                        .font(.headline).foregroundStyle(.secondary)
                }
                if (filters.active || empty) && discover.selectable.nextPage != nil {
                    Button("Load More Titles", action: more).actionChip()
                }
            }
        }.frame(maxWidth: .infinity)
    }
}

struct LibraryFilters: View {
    let options: CoreLibrarySelectable
    @EnvironmentObject private var core: CoreBridge

    var body: some View {
        let type = options.types.first(where: \.selected)?.label ?? "All"
        let sort = options.sorts.first(where: \.selected)?.label ?? "Sort"
        return HStack(spacing: Theme.Space.md) {
            if !options.types.isEmpty {
                Menu {
                    ForEach(options.types) { item in
                        choice(item.label, item.selected, item.request)
                    }
                } label: { BrowsePill(type, highlighted: true) }
                .accessibilityLabel("Type, \(type)")
            }
            #if !os(tvOS)
            Spacer(minLength: 0)
            #endif
            if !options.sorts.isEmpty {
                Menu {
                    ForEach(options.sorts) { item in
                        choice(item.label, item.selected, item.request)
                    }
                } label: { BrowsePill(sort, icon: "arrow.up.arrow.down") }
                .accessibilityLabel("Sort by, \(sort)")
            }
        }
        #if !os(tvOS)
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        #endif
    }

    private func choice(_ title: String, _ selected: Bool, _ request: CoreLibraryRequest) -> some View {
        Button { if !selected { core.selectLibrary(request) } } label: {
            if selected { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }
}
