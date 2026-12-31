import AVFoundation
import SwiftUI

struct ContentView: View {
    @ObservedObject var store: TvGoStore
    @ObservedObject var adProxy: AdShieldProxy
    @AppStorage("tvgoTheme") private var themePrefRaw: String = ThemePreference.system.rawValue
    @Environment(\.colorScheme) private var colorScheme

    @State private var player = AVPlayer()
    @State private var isBuffering = false
    @State private var playbackError: String?
    @State private var showAdPopover = false
    @State private var playerItemObserver: NSKeyValueObservation?

    private let avatarColors: [LinearGradient] = [
        LinearGradient(colors: [.cyan, .blue], startPoint: .topLeading, endPoint: .bottomTrailing),
        LinearGradient(colors: [.purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing),
        LinearGradient(colors: [.pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing),
        LinearGradient(colors: [.mint, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing),
        LinearGradient(colors: [.indigo, .purple], startPoint: .topLeading, endPoint: .bottomTrailing),
    ]

    private var themePref: ThemePreference {
        ThemePreference(rawValue: themePrefRaw) ?? .system
    }

    var body: some View {
        NavigationSplitView {
            sidebarView
                .navigationSplitViewColumnWidth(min: 230, ideal: 260, max: 320)
        } detail: {
            ZStack {
                ambientBackground
                VStack(spacing: 0) {
                    playerStage
                    Divider().opacity(0.4)
                    categoryBar
                    channelGridArea
                }
            }
        }
        .navigationTitle("")
        .toolbar {
            ToolbarItem(placement: .navigation) {
                HStack(spacing: 8) {
                    TvGoMark(size: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("TvGo")
                            .font(.subheadline.weight(.heavy))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [.cyan, .purple, .pink, .orange],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .lineLimit(1)
                        Text("\(store.channels.count) channels")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .fixedSize(horizontal: true, vertical: false)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                // Search field
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    TextField("Search channels or countries…", text: $store.searchQuery)
                        .textFieldStyle(.plain)
                        .frame(width: 210)
                    if !store.searchQuery.isEmpty {
                        Button {
                            store.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                )

                // Ad Shield Button
                Button {
                    showAdPopover.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: store.adShieldEnabled ? "checkmark.shield.fill" : "shield.slash")
                            .foregroundStyle(store.adShieldEnabled ? .green : .orange)
                        Text("Ad Shield")
                            .font(.caption.weight(.semibold))
                        Text("\(adProxy.totalBlocked)")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background((store.adShieldEnabled ? Color.green : Color.orange).opacity(0.2), in: Capsule())
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background((store.adShieldEnabled ? Color.green : Color.orange).opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showAdPopover) {
                    adShieldPopover
                }

                // Theme Switcher
                Picker("Theme", selection: $themePrefRaw) {
                    ForEach(ThemePreference.allCases) { pref in
                        Image(systemName: pref.icon).tag(pref.rawValue)
                            .help(pref.label)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 120)
                .fixedSize()
            }
        }
        .preferredColorScheme(themePref.colorScheme)
        .onChange(of: store.adShieldEnabled) { _, newVal in
            adProxy.isEnabled = newVal
            if let current = store.currentChannel {
                play(current)
            }
        }
    }

    // MARK: - Ambient Background

    private var ambientBackground: some View {
        ZStack {
            (colorScheme == .dark ? Color(red: 0.035, green: 0.045, blue: 0.09) : Color(red: 0.945, green: 0.96, blue: 0.99))
                .ignoresSafeArea()

            GeometryReader { geo in
                Circle()
                    .fill(Color.cyan.opacity(colorScheme == .dark ? 0.14 : 0.10))
                    .frame(width: 420, height: 420)
                    .blur(radius: 100)
                    .offset(x: -80, y: -120)

                Circle()
                    .fill(Color.purple.opacity(colorScheme == .dark ? 0.14 : 0.09))
                    .frame(width: 440, height: 440)
                    .blur(radius: 110)
                    .offset(x: geo.size.width - 280, y: -90)

                Circle()
                    .fill(Color.pink.opacity(colorScheme == .dark ? 0.10 : 0.07))
                    .frame(width: 360, height: 360)
                    .blur(radius: 100)
                    .offset(x: geo.size.width * 0.35, y: geo.size.height - 220)
            }
            .ignoresSafeArea()
        }
    }

    // MARK: - Sidebar (Countries)

    private var sidebarView: some View {
        List(selection: $store.sidebarSelection) {
            Section("Library") {
                sidebarRow(icon: "globe", title: "All Countries", count: store.channels.count, tag: .all)
                sidebarRow(icon: "star.fill", title: "Favorites", count: store.favorites.count, tag: .favorites, tint: .orange)
                sidebarRow(icon: "clock.fill", title: "Recently Watched", count: store.recentIds.count, tag: .recent, tint: .cyan)
            }

            Section {
                TextField("Filter countries…", text: $store.countrySearchQuery)
                    .textFieldStyle(.roundedBorder)
                    .padding(.vertical, 2)

                ForEach(store.filteredCountries) { c in
                    HStack(spacing: 8) {
                        Text(c.flag)
                            .font(.title3)
                        Text(c.name)
                            .lineLimit(1)
                        Spacer()
                        Text("\(c.count)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.07), in: Capsule())
                    }
                    .tag(SidebarSelection.country(c.code))
                }
            } header: {
                Text("Countries (\(store.countries.count))")
            }
        }
        .listStyle(.sidebar)
    }

    private func sidebarRow(icon: String, title: String, count: Int, tag: SidebarSelection, tint: Color = .purple) -> some View {
        HStack {
            Label {
                Text(title)
            } icon: {
                Image(systemName: icon)
                    .foregroundStyle(tint)
            }
            Spacer()
            Text("\(count)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.07), in: Capsule())
        }
        .tag(tag)
    }

    // MARK: - Player Stage

    private var playerStage: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                if store.currentChannel != nil {
                    NativeAVPlayerView(player: player)
                        .frame(maxWidth: .infinity)
                        .frame(height: 330)
                        .background(Color.black)

                    if isBuffering {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.cyan)
                            Text("Connecting ad-free stream…")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.black.opacity(0.75), in: Capsule())
                        .padding(14)
                    } else if let errText = playbackError {
                        VStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.title2)
                                .foregroundStyle(.orange)
                            Text(errText)
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                            HStack(spacing: 10) {
                                if let ch = store.currentChannel {
                                    Button("Retry Direct") {
                                        play(ch, useProxy: false)
                                    }
                                    .buttonStyle(.borderedProminent)
                                }
                                Button("Next Channel") {
                                    stepChannel(1)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(20)
                        .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    IdleHeroStage(
                        channelCount: store.channels.count,
                        countryCount: store.countries.count,
                        onPlayFeatured: playFeatured
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: 310)
                }
            }

            // Now Playing Bar
            HStack(spacing: 14) {
                if let ch = store.currentChannel {
                    let cm = store.countryMeta(for: ch.country)
                    channelLogoView(ch, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(ch.name)
                                .font(.headline.weight(.bold))
                                .lineLimit(1)

                            Text("LIVE")
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(.pink)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.pink.opacity(0.16), in: Capsule())

                            Text(store.adShieldEnabled ? "Ad-Free" : "Shield Paused")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(store.adShieldEnabled ? .green : .orange)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background((store.adShieldEnabled ? Color.green : Color.orange).opacity(0.15), in: Capsule())
                        }
                        Text("\(cm.flag) \(cm.name) · \(ch.group)\(ch.language.isEmpty ? "" : " · \(ch.language)")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    TvGoMark(size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Select a channel below to begin watching")
                            .font(.headline.weight(.semibold))
                        Text("Hardware-accelerated Apple Silicon playback · Separated by country")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                HStack(spacing: 8) {
                    Button { stepChannel(-1) } label: {
                        Image(systemName: "backward.end.fill")
                    }
                    .disabled(store.filteredChannels.isEmpty)
                    .help("Previous channel")

                    Button { stepChannel(1) } label: {
                        Image(systemName: "forward.end.fill")
                    }
                    .disabled(store.filteredChannels.isEmpty)
                    .help("Next channel")

                    if let ch = store.currentChannel {
                        Button {
                            store.toggleFavorite(ch.id)
                        } label: {
                            Image(systemName: store.isFavorite(ch.id) ? "star.fill" : "star")
                                .foregroundStyle(store.isFavorite(ch.id) ? .orange : .primary)
                        }
                        .help("Toggle Favorite")
                    }
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background(.ultraThinMaterial)
        }
    }

    // MARK: - Category Filter Bar

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryChip(title: "All Categories", value: "ALL")
                ForEach(store.availableCategories, id: \.0) { cat, count in
                    categoryChip(title: "\(cat) (\(count))", value: cat)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
        }
    }

    private func categoryChip(title: String, value: String) -> some View {
        let active = store.selectedCategory == value
        return Button {
            store.selectedCategory = value
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(active ? .white : .primary)
                .background(
                    active
                    ? AnyShapeStyle(LinearGradient(colors: [.cyan, .purple], startPoint: .leading, endPoint: .trailing))
                    : AnyShapeStyle(Color.primary.opacity(0.07)),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Channel Grid

    private var channelGridArea: some View {
        let list = store.filteredChannels
        return Group {
            if list.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "tv.slash")
                        .font(.system(size: 42))
                        .foregroundStyle(.secondary)
                    Text("No channels match your filters")
                        .font(.headline)
                    Button("Reset Filters") {
                        store.sidebarSelection = .all
                        store.selectedCategory = "ALL"
                        store.searchQuery = ""
                    }
                    .buttonStyle(.borderedProminent)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 215, maximum: 280), spacing: 14)],
                        spacing: 14
                    ) {
                        ForEach(list) { ch in
                            channelCard(ch)
                        }
                    }
                    .padding(18)
                }
            }
        }
    }

    private func channelCard(_ ch: Channel) -> some View {
        let isActive = store.currentChannel?.id == ch.id
        let isFav = store.isFavorite(ch.id)
        let cm = store.countryMeta(for: ch.country)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                channelLogoView(ch, size: 48)
                Spacer()
                Text(cm.flag)
                    .font(.title3)
                    .help(cm.name)
                Button {
                    store.toggleFavorite(ch.id)
                } label: {
                    Image(systemName: isFav ? "star.fill" : "star")
                        .font(.subheadline)
                        .foregroundStyle(isFav ? .orange : .secondary)
                        .padding(6)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(ch.name)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)

                HStack {
                    Text(ch.group)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 5))
                    Spacer()
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 6, height: 6)
                        Text("LIVE")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.green)
                    }
                }
            }
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.055) : Color.white.opacity(0.88))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(
                    isActive
                    ? AnyShapeStyle(LinearGradient(colors: [.cyan, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing))
                    : AnyShapeStyle(Color.primary.opacity(0.09)),
                    lineWidth: isActive ? 2 : 1
                )
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.06), radius: 10, y: 4)
        .contentShape(Rectangle())
        .onTapGesture {
            play(ch)
        }
    }

    private func channelLogoView(_ ch: Channel, size: CGFloat) -> some View {
        let grad = avatarColors[abs(ch.name.hashValue) % avatarColors.count]
        return ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(Color.primary.opacity(0.06))

            if let logoURL = URL(string: ch.logo), !ch.logo.isEmpty {
                AsyncImage(url: logoURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                            .padding(5)
                    default:
                        fallbackEmblem(ch.initials, grad: grad, size: size)
                    }
                }
            } else {
                fallbackEmblem(ch.initials, grad: grad, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
    }

    private func fallbackEmblem(_ initials: String, grad: LinearGradient, size: CGFloat) -> some View {
        ZStack {
            grad
            Text(initials)
                .font(.system(size: size * 0.34, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
        }
    }

    private var adShieldPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("TvGo Ad Shield")
                        .font(.headline)
                    Text("Local HLS ad-break & tracker filter")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: $store.adShieldEnabled)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }

            Divider()

            VStack(spacing: 7) {
                statRow("SSAI / SCTE-35 Breaks Stripped", value: adProxy.ssaiStripped)
                statRow("Ad Discontinuity Pods Blocked", value: adProxy.podsBlocked)
                statRow("Ad & Tracker Requests Blocked", value: adProxy.trackersBlocked)
            }
            .padding(10)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))

            Text("Intercepts HLS playlists locally before AVPlayer decodes them, removing server-side ad breaks.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 300)
    }

    private func statRow(_ label: String, value: Int) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text("\(value)")
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(.green)
        }
    }

    // MARK: - Playback Controls

    private func play(_ channel: Channel, useProxy: Bool = true) {
        store.currentChannel = channel
        store.recordRecent(channel.id)
        isBuffering = true
        playbackError = nil

        let shouldProxy = useProxy && store.adShieldEnabled
        let targetURL = shouldProxy
            ? (adProxy.proxiedURL(for: channel.url) ?? URL(string: channel.url))
            : URL(string: channel.url)
        guard let playURL = targetURL else {
            isBuffering = false
            playbackError = "Invalid stream URL"
            return
        }

        let item = AVPlayerItem(url: playURL)
        playerItemObserver = item.observe(\.status, options: [.new]) { observedItem, _ in
            DispatchQueue.main.async {
                if observedItem.status == .readyToPlay {
                    self.isBuffering = false
                    self.playbackError = nil
                } else if observedItem.status == .failed {
                    if shouldProxy && self.store.currentChannel?.id == channel.id {
                        // Automatically fall back to direct playback if CDN rejects proxy rewriting
                        self.play(channel, useProxy: false)
                    } else {
                        self.isBuffering = false
                        self.playbackError = observedItem.error?.localizedDescription ?? "Stream unavailable"
                    }
                }
            }
        }
        player.replaceCurrentItem(with: item)
        player.play()
    }

    private func playFeatured() {
        let pool = store.filteredChannels
        guard !pool.isEmpty else { return }
        let pick = pool.prefix(30).randomElement() ?? pool[0]
        play(pick)
    }

    private func stepChannel(_ delta: Int) {
        let list = store.filteredChannels
        guard !list.isEmpty else { return }
        if let cur = store.currentChannel, let idx = list.firstIndex(where: { $0.id == cur.id }) {
            let nextIdx = (idx + delta + list.count) % list.count
            play(list[nextIdx])
        } else {
            play(list[0])
        }
    }
}
