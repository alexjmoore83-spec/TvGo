import Foundation
import SwiftUI

struct Channel: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let country: String
    let group: String
    let language: String
    let logo: String
    let url: String
    let cors: Bool

    var initials: String {
        let parts = name.split(whereSeparator: { $0.isWhitespace })
        if parts.count >= 2 {
            return String(parts[0].prefix(1) + parts[1].prefix(1)).uppercased()
        }
        return String(name.prefix(2)).uppercased()
    }
}

struct CountryMeta: Codable, Identifiable, Hashable {
    let code: String
    let name: String
    let flag: String
    let count: Int
    let webCount: Int

    var id: String { code }
}

struct ChannelCatalog: Codable {
    let generatedAt: String
    let totalChannels: Int
    let webPlayableChannels: Int
    let totalCountries: Int
    let countries: [CountryMeta]
    let channels: [Channel]
}

enum SidebarSelection: Hashable {
    case all
    case favorites
    case recent
    case country(String)
}

enum ThemePreference: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "Auto"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var icon: String {
        switch self {
        case .system: return "laptopcomputer"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

@MainActor
final class TvGoStore: ObservableObject {
    @Published var countries: [CountryMeta] = []
    @Published var channels: [Channel] = []
    @Published var sidebarSelection: SidebarSelection? = .all
    @Published var selectedCategory: String = "ALL"
    @Published var searchQuery: String = ""
    @Published var countrySearchQuery: String = ""
    @Published var currentChannel: Channel?
    @Published var favorites: Set<String> = []
    @Published var recentIds: [String] = []
    @Published var adShieldEnabled: Bool = true
    @Published var loadError: String?

    private let favKey = "tvgo_mac_favorites"
    private let recentKey = "tvgo_mac_recent"
    private var countryLookup: [String: CountryMeta] = [:]

    init() {
        loadUserDefaults()
        loadCatalog()
    }

    func loadUserDefaults() {
        if let savedFavs = UserDefaults.standard.array(forKey: favKey) as? [String] {
            favorites = Set(savedFavs)
        }
        if let savedRecent = UserDefaults.standard.array(forKey: recentKey) as? [String] {
            recentIds = savedRecent
        }
    }

    func loadCatalog() {
        let candidateURLs: [URL?] = [
            Bundle.main.url(forResource: "channels", withExtension: "json"),
            Bundle.module.url(forResource: "channels", withExtension: "json"),
            Bundle.main.url(forResource: "channels", withExtension: "json", subdirectory: "Resources"),
            Bundle.module.url(forResource: "channels", withExtension: "json", subdirectory: "Resources")
        ]

        guard let url = candidateURLs.compactMap({ $0 }).first else {
            loadError = "Could not locate channels.json in app bundle."
            return
        }

        do {
            let data = try Data(contentsOf: url)
            let catalog = try JSONDecoder().decode(ChannelCatalog.self, from: data)
            self.countries = catalog.countries
            self.channels = catalog.channels
            self.countryLookup = Dictionary(uniqueKeysWithValues: catalog.countries.map { ($0.code, $0) })
        } catch {
            loadError = "Failed to decode channels: \(error.localizedDescription)"
        }
    }

    func countryMeta(for code: String) -> CountryMeta {
        countryLookup[code] ?? CountryMeta(code: code, name: code, flag: "🌍", count: 0, webCount: 0)
    }

    func isFavorite(_ id: String) -> Bool {
        favorites.contains(id)
    }

    func toggleFavorite(_ id: String) {
        if favorites.contains(id) {
            favorites.remove(id)
        } else {
            favorites.insert(id)
        }
        UserDefaults.standard.set(Array(favorites), forKey: favKey)
    }

    func recordRecent(_ id: String) {
        recentIds = [id] + recentIds.filter { $0 != id }
        if recentIds.count > 40 {
            recentIds = Array(recentIds.prefix(40))
        }
        UserDefaults.standard.set(recentIds, forKey: recentKey)
    }

    var filteredCountries: [CountryMeta] {
        let q = countrySearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return countries }
        return countries.filter {
            $0.name.lowercased().contains(q) || $0.code.lowercased().contains(q)
        }
    }

    var baseChannelsForSelection: [Channel] {
        switch sidebarSelection ?? .all {
        case .all:
            return channels
        case .favorites:
            return channels.filter { favorites.contains($0.id) }
        case .recent:
            let order = Dictionary(uniqueKeysWithValues: recentIds.enumerated().map { ($1, $0) })
            return channels
                .filter { order[$0.id] != nil }
                .sorted { (order[$0.id] ?? 0) < (order[$1.id] ?? 0) }
        case .country(let code):
            return channels.filter { $0.country == code }
        }
    }

    var availableCategories: [(String, Int)] {
        var counts: [String: Int] = [:]
        for ch in baseChannelsForSelection {
            counts[ch.group, default: 0] += 1
        }
        return counts.sorted { $0.value > $1.value }.prefix(12).map { ($0.key, $0.value) }
    }

    var filteredChannels: [Channel] {
        var list = baseChannelsForSelection
        if selectedCategory != "ALL" {
            list = list.filter { $0.group == selectedCategory }
        }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter { ch in
                let cm = countryMeta(for: ch.country)
                return ch.name.lowercased().contains(q) ||
                    ch.group.lowercased().contains(q) ||
                    ch.country.lowercased().contains(q) ||
                    cm.name.lowercased().contains(q) ||
                    ch.language.lowercased().contains(q)
            }
        }
        return list
    }
}
