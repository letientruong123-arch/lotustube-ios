import AVKit
import ImageIO
import SwiftUI
import UIKit

// MARK: - Theme & Wallpaper Background

enum LotusTheme {
    static let accent = Color(red: 0.96, green: 0.25, blue: 0.45)
    static let accentSoft = Color(red: 0.98, green: 0.46, blue: 0.62)
    static let cardBG = Color(red: 0.11, green: 0.08, blue: 0.13).opacity(0.78)
    static let surfaceBG = Color(red: 0.08, green: 0.05, blue: 0.09).opacity(0.88)
    static let border = Color.white.opacity(0.12)

    static func font(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .bold, .heavy, .black: name = "PlusJakartaSans-Bold"
        case .semibold: name = "PlusJakartaSans-SemiBold"
        case .medium: name = "PlusJakartaSans-Medium"
        default: name = "PlusJakartaSans-Regular"
        }
        if UIFont(name: name, size: size) != nil {
            return .custom(name, size: size)
        }
        return .system(size: size, weight: weight)
    }
}

struct LotusWallpaperBackground: View {
    let opacity: Double
    private static let cachedImage: UIImage? = {
        guard let url = Bundle.main.url(forResource: "wallpaper", withExtension: "webp"),
              let data = try? Data(contentsOf: url) as CFData,
              let src = CGImageSourceCreateWithData(data, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            return UIImage(named: "wallpaper.webp")
        }
        return UIImage(cgImage: cg)
    }()

    var body: some View {
        ZStack {
            Color(red: 0.07, green: 0.047, blue: 0.078)
                .ignoresSafeArea()

            if let uiImage = Self.cachedImage {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .ignoresSafeArea()
                    .opacity(max(0.08, min(opacity, 0.75)))
            }

            LinearGradient(
                colors: [
                    Color.black.opacity(0.55),
                    Color(red: 0.08, green: 0.04, blue: 0.10).opacity(0.62),
                    Color.black.opacity(0.78)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        }
    }
}

// MARK: - Root Shell

struct RootView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlayerManager

    @State private var selectedTab: AppTab = .home
    @State private var navPath: [NavDestination] = []
    @State private var searchText: String = ""
    @State private var isSearchActive: Bool = false
    @State private var suggestions: [String] = []
    @State private var suggestTask: Task<Void, Never>?

    var body: some View {
        ZStack(alignment: .bottom) {
            LotusWallpaperBackground(opacity: settings.wallpaperOpacity)

            VStack(spacing: 0) {
                topBar

                if isSearchActive, !suggestions.isEmpty {
                    suggestionsDropdown
                }

                NavigationStack(path: $navPath) {
                    tabContent
                        .navigationDestination(for: NavDestination.self) { dest in
                            destinationView(for: dest)
                                .toolbar(.hidden, for: .navigationBar)
                        }
                }
                .background(Color.clear)
            }

            // Mini-player + Bottom tab bar
            VStack(spacing: 0) {
                if let current = player.currentItem, !player.isWatchExpanded {
                    MiniPlayerBar(item: current)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 6)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                bottomTabBar
            }

            // Full Watch Sheet Overlay
            if player.isWatchExpanded, let current = player.currentItem {
                WatchOverlayView(
                    item: current,
                    onOpenChannel: { channelId, channelTitle in
                        player.isWatchExpanded = false
                        navPath.append(.channel(id: channelId, title: channelTitle))
                    }
                )
                .transition(.move(edge: .bottom))
                .zIndex(20)
            }
        }
        .fullScreenCover(isPresented: $player.isFullscreen, onDismiss: {
            player.exitFullscreen()
        }) {
            FullscreenVideoView()
                .environmentObject(player)
                .environmentObject(library)
                .environmentObject(settings)
        }
        .animation(.easeInOut(duration: 0.22), value: player.isWatchExpanded)
    }

    // MARK: - Top Bar with Go Back ("← Quay lại") Button

    private var topBar: some View {
        HStack(spacing: 10) {
            if !navPath.isEmpty || isSearchActive {
                Button {
                    if isSearchActive {
                        isSearchActive = false
                        suggestions = []
                    } else if !navPath.isEmpty {
                        navPath.removeLast()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text("Quay lại")
                            .font(LotusTheme.font(13, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.14), in: Capsule())
                }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(LotusTheme.accent)
                    Text("LOTUSTUBE")
                        .font(LotusTheme.font(16, weight: .bold))
                        .foregroundStyle(.white)
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.65))
                TextField("Tìm video, nhạc, kênh...", text: $searchText, onEditingChanged: { editing in
                    isSearchActive = editing
                })
                .font(LotusTheme.font(14))
                .foregroundStyle(.white)
                .submitLabel(.search)
                .onSubmit {
                    submitSearch(searchText)
                }
                .onChange(of: searchText) { _, newValue in
                    fetchSuggestionsDebounced(newValue)
                }

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        suggestions = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.12), in: Capsule())
            .overlay(Capsule().stroke(LotusTheme.border, lineWidth: 1))
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(.ultraThinMaterial.opacity(0.45))
    }

    private var suggestionsDropdown: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(suggestions, id: \.self) { sug in
                    Button {
                        searchText = sug
                        submitSearch(sug)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 13))
                                .foregroundStyle(.white.opacity(0.6))
                            Text(sug)
                                .font(LotusTheme.font(14))
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                    Divider().background(Color.white.opacity(0.08))
                }
            }
        }
        .frame(maxHeight: 220)
        .background(LotusTheme.surfaceBG)
    }

    private func fetchSuggestionsDebounced(_ query: String) {
        suggestTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            suggestions = []
            return
        }
        suggestTask = Task {
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled else { return }
            let list = await InnertubeService.shared.fetchSuggestions(query: trimmed)
            await MainActor.run {
                self.suggestions = Array(list.prefix(8))
            }
        }
    }

    private func submitSearch(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSearchActive = false
        suggestions = []
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        library.recordTasteBrowse(query: trimmed)
        navPath.append(.search(query: trimmed))
    }

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .home:
            HomeFeedView(onOpenChannel: { cid, title in
                navPath.append(.channel(id: cid, title: title))
            })
        case .shorts:
            ShortsFeedView()
        case .subscriptions:
            SubscriptionsView(onOpenChannel: { cid, title in
                navPath.append(.channel(id: cid, title: title))
            })
        case .library:
            LibraryView(onOpenPlaylist: { pid in
                navPath.append(.playlist(id: pid))
            })
        case .settings:
            SettingsView()
        }
    }

    @ViewBuilder
    private func destinationView(for dest: NavDestination) -> some View {
        switch dest {
        case .search(let query):
            SearchResultsView(query: query) { cid, title in
                navPath.append(.channel(id: cid, title: title))
            }
        case .channel(let id, let title):
            ChannelDetailView(channelId: id, fallbackTitle: title)
        case .playlist(let id):
            PlaylistDetailView(playlistId: id)
        }
    }

    private var bottomTabBar: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.allCases) { tab in
                Button {
                    selectedTab = tab
                    navPath.removeAll()
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 17, weight: selectedTab == tab ? .bold : .medium))
                        Text(tab.title)
                            .font(LotusTheme.font(10, weight: selectedTab == tab ? .semibold : .regular))
                            .lineLimit(1)
                    }
                    .foregroundStyle(selectedTab == tab ? LotusTheme.accentSoft : .white.opacity(0.7))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
            }
        }
        .padding(.horizontal, 6)
        .background(
            Color(red: 0.06, green: 0.04, blue: 0.08).opacity(0.94)
                .overlay(Rectangle().frame(height: 0.7).foregroundStyle(LotusTheme.border), alignment: .top)
        )
    }
}

// MARK: - Home Feed (Local Device Taste Recommendations)

struct HomeFeedView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var player: PlayerManager

    let onOpenChannel: (String, String) -> Void

    @State private var videos: [MediaItem] = []
    @State private var isLoading = false
    @State private var selectedCategory: TasteCategory? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                tasteHeaderCard
                categoryChips

                if isLoading && videos.isEmpty {
                    ProgressView("Đang tải đề xuất phù hợp với bạn...")
                        .tint(LotusTheme.accent)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 240)
                } else {
                    LazyVStack(spacing: 14) {
                        ForEach(videos) { item in
                            VideoCardRow(item: item) {
                                player.play(item)
                            } onOpenChannel: {
                                if !item.channelId.isEmpty {
                                    onOpenChannel(item.channelId, item.channelTitle)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, player.currentItem != nil ? 135 : 80)
        }
        .refreshable {
            await loadFeed(forceCategory: selectedCategory)
        }
        .task {
            if videos.isEmpty {
                await loadFeed(forceCategory: nil)
            }
        }
    }

    private var tasteHeaderCard: some View {
        HStack(spacing: 10) {
            Image(systemName: library.primaryTasteCategory?.iconName ?? "sparkles")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(LotusTheme.accentSoft)
                .padding(8)
                .background(LotusTheme.accent.opacity(0.22), in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text("Đề xuất trên thiết bị")
                    .font(LotusTheme.font(13, weight: .bold))
                    .foregroundStyle(.white)
                Text(library.tasteSummary)
                    .font(LotusTheme.font(12))
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(2)
            }
            Spacer()
            Button {
                Task { await loadFeed(forceCategory: selectedCategory) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(8)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
        }
        .padding(12)
        .background(LotusTheme.cardBG, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(LotusTheme.border, lineWidth: 1))
    }

    private var categoryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chipButton(title: "Cho bạn", icon: "wand.and.stars", isActive: selectedCategory == nil) {
                    selectedCategory = nil
                    Task { await loadFeed(forceCategory: nil) }
                }
                ForEach(TasteCategory.allCases) { cat in
                    chipButton(title: cat.displayName, icon: cat.iconName, isActive: selectedCategory == cat) {
                        selectedCategory = cat
                        if let seed = cat.seedQueries.first {
                            library.recordTasteBrowse(query: seed)
                        }
                        Task { await loadFeed(forceCategory: cat) }
                    }
                }
            }
        }
    }

    private func chipButton(title: String, icon: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                Text(title)
                    .font(LotusTheme.font(12, weight: .semibold))
            }
            .foregroundStyle(isActive ? .white : .white.opacity(0.82))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(isActive ? LotusTheme.accent : Color.white.opacity(0.11), in: Capsule())
            .overlay(Capsule().stroke(isActive ? Color.clear : LotusTheme.border, lineWidth: 1))
        }
    }

    private func loadFeed(forceCategory: TasteCategory?) async {
        isLoading = true
        let result: [MediaItem]
        if let cat = forceCategory {
            let q = cat.seedQueries.randomElement() ?? cat.displayName
            result = await InnertubeService.shared.search(query: q).filter { !$0.isShort }
        } else {
            result = await InnertubeService.shared.fetchHomeFeed(
                tasteCategories: library.topTasteCategories(limit: 3),
                recentQueries: library.taste.recentQueries
            )
        }
        await MainActor.run {
            self.videos = result
            self.isLoading = false
        }
    }
}

// MARK: - Reusable Video Card

struct VideoCardRow: View {
    let item: MediaItem
    let onTap: () -> Void
    var onOpenChannel: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onTap) {
                VStack(alignment: .leading, spacing: 10) {
                    ZStack(alignment: .bottomTrailing) {
                        AsyncImage(url: URL(string: item.thumbnailURL)) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable().scaledToFill()
                            default:
                                Rectangle()
                                    .fill(Color.white.opacity(0.08))
                                    .overlay(Image(systemName: "play.rectangle").foregroundStyle(.white.opacity(0.35)))
                            }
                        }
                        .frame(height: 200)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 14))

                        if item.isLive {
                            Text("TRỰC TIẾP")
                                .font(LotusTheme.font(10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.red, in: RoundedRectangle(cornerRadius: 6))
                                .padding(8)
                        } else if !item.durationText.isEmpty {
                            Text(item.durationText)
                                .font(LotusTheme.font(11, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 6))
                                .padding(8)
                        }
                    }

                    Text(item.title)
                        .font(LotusTheme.font(14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .buttonStyle(.plain)

            HStack(spacing: 6) {
                if !item.channelTitle.isEmpty {
                    Button {
                        onOpenChannel?()
                    } label: {
                        Text(item.channelTitle)
                            .font(LotusTheme.font(12, weight: .medium))
                            .foregroundStyle(LotusTheme.accentSoft)
                    }
                    .buttonStyle(.plain)
                }
                if !item.viewCountText.isEmpty {
                    Text("• \(item.viewCountText)")
                        .font(LotusTheme.font(12))
                        .foregroundStyle(.white.opacity(0.7))
                }
                if !item.publishedText.isEmpty {
                    Text("• \(item.publishedText)")
                        .font(LotusTheme.font(12))
                        .foregroundStyle(.white.opacity(0.65))
                }
            }
            .lineLimit(1)
        }
        .padding(10)
        .background(LotusTheme.cardBG, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(LotusTheme.border, lineWidth: 1))
    }
}

// MARK: - Search Results

struct SearchResultsView: View {
    @EnvironmentObject var player: PlayerManager
    let query: String
    let onOpenChannel: (String, String) -> Void

    @State private var results: [MediaItem] = []
    @State private var isLoading = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Kết quả cho: \"\(query)\"")
                    .font(LotusTheme.font(15, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.top, 6)

                if isLoading {
                    ProgressView("Đang tìm kiếm...")
                        .tint(LotusTheme.accent)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 220)
                } else if results.isEmpty {
                    Text("Không tìm thấy video phù hợp.")
                        .font(LotusTheme.font(14))
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(.top, 30)
                } else {
                    LazyVStack(spacing: 14) {
                        ForEach(results) { item in
                            VideoCardRow(item: item) {
                                player.play(item)
                            } onOpenChannel: {
                                if !item.channelId.isEmpty {
                                    onOpenChannel(item.channelId, item.channelTitle)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, player.currentItem != nil ? 135 : 80)
        }
        .background(Color.clear)
        .task(id: query) {
            isLoading = true
            results = await InnertubeService.shared.search(query: query)
            isLoading = false
        }
    }
}

// MARK: - Shorts Feed

struct ShortsFeedView: View {
    @EnvironmentObject var player: PlayerManager
    @State private var shorts: [MediaItem] = []
    @State private var isLoading = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Shorts nổi bật")
                    .font(LotusTheme.font(16, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.top, 8)

                if isLoading {
                    ProgressView("Đang tải Shorts...")
                        .tint(LotusTheme.accent)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 220)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(shorts) { item in
                            Button {
                                player.upNext = shorts.filter { $0.id != item.id }
                                player.play(item)
                            } label: {
                                ZStack(alignment: .bottomLeading) {
                                    AsyncImage(url: URL(string: item.thumbnailURL)) { phase in
                                        switch phase {
                                        case .success(let image): image.resizable().scaledToFill()
                                        default: Color.white.opacity(0.08)
                                        }
                                    }
                                    .frame(height: 250)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 16))

                                    LinearGradient(
                                        colors: [.clear, .black.opacity(0.85)],
                                        startPoint: .center,
                                        endPoint: .bottom
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 16))

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.title)
                                            .font(LotusTheme.font(12, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(2)
                                        if !item.viewCountText.isEmpty {
                                            Text(item.viewCountText)
                                                .font(LotusTheme.font(11))
                                                .foregroundStyle(.white.opacity(0.75))
                                        }
                                    }
                                    .padding(10)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, player.currentItem != nil ? 135 : 80)
        }
        .task {
            if shorts.isEmpty {
                isLoading = true
                shorts = await InnertubeService.shared.fetchShorts()
                isLoading = false
            }
        }
    }
}

// MARK: - Subscriptions

struct SubscriptionsView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlayerManager
    let onOpenChannel: (String, String) -> Void

    @State private var feed: [MediaItem] = []
    @State private var isLoading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Kênh đã đăng ký (\(library.subscriptions.count))")
                    .font(LotusTheme.font(16, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.top, 8)

                if library.subscriptions.isEmpty {
                    Text("Bạn chưa đăng ký kênh nào. Nhấn \"Đăng ký\" khi xem video để theo dõi kênh qua RSS.")
                        .font(LotusTheme.font(13))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(14)
                        .background(LotusTheme.cardBG, in: RoundedRectangle(cornerRadius: 14))
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(library.subscriptions) { sub in
                                Button {
                                    onOpenChannel(sub.id, sub.title)
                                } label: {
                                    Text(sub.title)
                                        .font(LotusTheme.font(12, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(LotusTheme.accent.opacity(0.25), in: Capsule())
                                        .overlay(Capsule().stroke(LotusTheme.border, lineWidth: 1))
                                }
                            }
                        }
                    }

                    if isLoading {
                        ProgressView("Đang cập nhật video mới...")
                            .tint(LotusTheme.accent)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 180)
                    } else {
                        LazyVStack(spacing: 14) {
                            ForEach(feed) { item in
                                VideoCardRow(item: item) {
                                    player.play(item)
                                } onOpenChannel: {
                                    onOpenChannel(item.channelId, item.channelTitle)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, player.currentItem != nil ? 135 : 80)
        }
        .task(id: library.subscriptions.count) {
            guard !library.subscriptions.isEmpty else { return }
            isLoading = true
            feed = await InnertubeService.shared.fetchSubscriptionFeed(channels: library.subscriptions)
            isLoading = false
        }
    }
}

// MARK: - Channel Detail

struct ChannelDetailView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlayerManager

    let channelId: String
    let fallbackTitle: String
    @State private var info: ChannelInfo?
    @State private var isLoading = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let info {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(info.title)
                                .font(LotusTheme.font(18, weight: .bold))
                                .foregroundStyle(.white)
                            if !info.subscriberCountText.isEmpty {
                                Text(info.subscriberCountText)
                                    .font(LotusTheme.font(12))
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                        }
                        Spacer()
                        Button {
                            library.toggleSubscription(channelId: info.id, title: info.title, avatarURL: info.avatarURL)
                        } label: {
                            let sub = library.isSubscribed(info.id)
                            Text(sub ? "Đã đăng ký" : "Đăng ký")
                                .font(LotusTheme.font(13, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(sub ? Color.white.opacity(0.18) : LotusTheme.accent, in: Capsule())
                        }
                    }
                    .padding(14)
                    .background(LotusTheme.cardBG, in: RoundedRectangle(cornerRadius: 16))

                    LazyVStack(spacing: 14) {
                        ForEach(info.videos) { item in
                            VideoCardRow(item: item) {
                                player.play(item)
                            }
                        }
                    }
                } else if isLoading {
                    ProgressView("Đang tải kênh \(fallbackTitle)...")
                        .tint(LotusTheme.accent)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 240)
                } else {
                    Text("Không tải được thông tin kênh.")
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, player.currentItem != nil ? 135 : 80)
        }
        .task(id: channelId) {
            isLoading = true
            info = await InnertubeService.shared.fetchChannel(channelId: channelId)
            isLoading = false
        }
    }
}

// MARK: - Library & Playlists

struct LibraryView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlayerManager
    let onOpenPlaylist: (String) -> Void

    @State private var newPlaylistTitle = ""
    @State private var section: Int = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Mục thư viện", selection: $section) {
                    Text("Lịch sử (\(library.history.count))").tag(0)
                    Text("Yêu thích (\(library.liked.count))").tag(1)
                    Text("Xem sau (\(library.watchLater.count))").tag(2)
                    Text("Playlist (\(library.playlists.count))").tag(3)
                }
                .pickerStyle(.segmented)
                .padding(.top, 8)

                if section == 0 {
                    if !library.history.isEmpty {
                        Button("Xóa lịch sử xem") {
                            library.clearHistory()
                        }
                        .font(LotusTheme.font(12, weight: .semibold))
                        .foregroundStyle(LotusTheme.accentSoft)
                    }
                    ForEach(library.history) { entry in
                        VideoCardRow(item: entry.item) {
                            player.play(entry.item)
                        }
                    }
                } else if section == 1 {
                    ForEach(library.liked) { item in
                        VideoCardRow(item: item) {
                            player.play(item)
                        }
                    }
                } else if section == 2 {
                    ForEach(library.watchLater) { item in
                        VideoCardRow(item: item) {
                            player.play(item)
                        }
                    }
                } else {
                    HStack {
                        TextField("Tên playlist mới...", text: $newPlaylistTitle)
                            .font(LotusTheme.font(13))
                            .foregroundStyle(.white)
                            .padding(10)
                            .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                        Button("Tạo") {
                            library.createPlaylist(title: newPlaylistTitle)
                            newPlaylistTitle = ""
                        }
                        .font(LotusTheme.font(13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(LotusTheme.accent, in: RoundedRectangle(cornerRadius: 10))
                    }

                    ForEach(library.playlists) { pl in
                        Button {
                            onOpenPlaylist(pl.id)
                        } label: {
                            HStack {
                                Image(systemName: "music.note.list")
                                    .foregroundStyle(LotusTheme.accentSoft)
                                VStack(alignment: .leading) {
                                    Text(pl.title)
                                        .font(LotusTheme.font(14, weight: .semibold))
                                        .foregroundStyle(.white)
                                    Text("\(pl.items.count) video")
                                        .font(LotusTheme.font(12))
                                        .foregroundStyle(.white.opacity(0.65))
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                            .padding(12)
                            .background(LotusTheme.cardBG, in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, player.currentItem != nil ? 135 : 80)
        }
    }
}

struct PlaylistDetailView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlayerManager
    let playlistId: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let pl = library.playlists.first(where: { $0.id == playlistId }) {
                    HStack {
                        Text(pl.title)
                            .font(LotusTheme.font(18, weight: .bold))
                            .foregroundStyle(.white)
                        Spacer()
                        if let first = pl.items.first {
                            Button("Phát tất cả") {
                                player.upNext = Array(pl.items.dropFirst())
                                player.play(first)
                            }
                            .font(LotusTheme.font(13, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(LotusTheme.accent, in: Capsule())
                        }
                    }
                    .padding(.top, 8)

                    ForEach(pl.items) { item in
                        VideoCardRow(item: item) {
                            let idx = pl.items.firstIndex(where: { $0.id == item.id }) ?? 0
                            player.upNext = Array(pl.items.dropFirst(idx + 1))
                            player.play(item)
                        }
                    }
                } else {
                    Text("Playlist không tồn tại.")
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, player.currentItem != nil ? 135 : 80)
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var library: LibraryStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Cài đặt LOTUSTUBE")
                    .font(LotusTheme.font(18, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.top, 8)

                Group {
                    Toggle("Bắt đầu lại từ 0:00 (tắt lưu vị trí cũ)", isOn: Binding(
                        get: { !settings.resumePosition },
                        set: { settings.resumePosition = !$0 }
                    ))
                    Toggle("Tự động phát video tiếp theo", isOn: $settings.autoPlayNext)
                    Toggle("Tự động bỏ qua quảng cáo SponsorBlock", isOn: $settings.sponsorBlockEnabled)
                    Toggle("Hiển thị số Dislike (RYD)", isOn: $settings.showDislikes)
                }
                .font(LotusTheme.font(14))
                .foregroundStyle(.white)
                .tint(LotusTheme.accent)
                .padding(12)
                .background(LotusTheme.cardBG, in: RoundedRectangle(cornerRadius: 14))

                VStack(alignment: .leading, spacing: 8) {
                    Text("Độ sáng ảnh nền cá nhân: \(Int(settings.wallpaperOpacity * 100))%")
                        .font(LotusTheme.font(13, weight: .semibold))
                        .foregroundStyle(.white)
                    Slider(value: $settings.wallpaperOpacity, in: 0.08...0.65)
                        .tint(LotusTheme.accent)
                }
                .padding(12)
                .background(LotusTheme.cardBG, in: RoundedRectangle(cornerRadius: 14))

                VStack(alignment: .leading, spacing: 8) {
                    Text("Cá nhân hóa theo thiết bị")
                        .font(LotusTheme.font(14, weight: .bold))
                        .foregroundStyle(.white)
                    Text(library.tasteSummary)
                        .font(LotusTheme.font(12))
                        .foregroundStyle(.white.opacity(0.75))
                    Button("Đặt lại dữ liệu sở thích") {
                        library.resetTasteProfile()
                    }
                    .font(LotusTheme.font(13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.red.opacity(0.7), in: Capsule())
                }
                .padding(12)
                .background(LotusTheme.cardBG, in: RoundedRectangle(cornerRadius: 14))
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 140)
        }
    }
}

// MARK: - Mini Player Bar (with Previous & Next)

struct MiniPlayerBar: View {
    @EnvironmentObject var player: PlayerManager
    let item: MediaItem

    var body: some View {
        HStack(spacing: 10) {
            AsyncImage(url: URL(string: item.thumbnailURL)) { phase in
                switch phase {
                case .success(let img): img.resizable().scaledToFill()
                default: Color.white.opacity(0.1)
                }
            }
            .frame(width: 58, height: 38)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(LotusTheme.font(12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(item.channelTitle)
                    .font(LotusTheme.font(11))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                player.isWatchExpanded = true
            }

            Spacer()

            Button {
                player.playPrevious()
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(player.canGoPrevious ? .white : .white.opacity(0.3))
            }
            .disabled(!player.canGoPrevious)

            Button {
                player.togglePlayPause()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.white)
            }

            Button {
                player.playNext()
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(player.canGoNext ? .white : .white.opacity(0.3))
            }
            .disabled(!player.canGoNext)

            Button {
                player.closePlayer()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            Color(red: 0.14, green: 0.08, blue: 0.16).opacity(0.95),
            in: RoundedRectangle(cornerRadius: 16)
        )
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(LotusTheme.accent.opacity(0.45), lineWidth: 1))
    }
}

// MARK: - Watch Overlay (Previous Video + Fullscreen + Go Back)

struct WatchOverlayView: View {
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var settings: AppSettings

    let item: MediaItem
    let onOpenChannel: (String, String) -> Void

    @State private var showPlaylistPicker = false
    @State private var isDraggingSlider = false
    @State private var sliderTime: Double = 0

    var body: some View {
        ZStack {
            LotusWallpaperBackground(opacity: settings.wallpaperOpacity)

            VStack(spacing: 0) {
                // Header with Go Back & Collapse
                HStack(spacing: 10) {
                    Button {
                        player.isWatchExpanded = false
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.down")
                            Text("Thu gọn")
                                .font(LotusTheme.font(13, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.14), in: Capsule())
                    }

                    if player.canGoPrevious {
                        Button {
                            player.playPrevious()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.uturn.backward")
                                Text("Quay lại video trước")
                                    .font(LotusTheme.font(12, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.12), in: Capsule())
                        }
                    }

                    Spacer()

                    Button {
                        player.closePlayer()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(8)
                            .background(Color.white.opacity(0.14), in: Circle())
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)

                // Video Player Surface
                ZStack {
                    VideoSurface(player: player.player, showsPlaybackControls: true)
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .background(Color.black)

                    if player.isLoading {
                        ProgressView("Đang tải luồng phát...")
                            .tint(LotusTheme.accent)
                            .foregroundStyle(.white)
                            .padding(14)
                            .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
                    } else if let err = player.errorMessage {
                        VStack(spacing: 8) {
                            Text(err)
                                .font(LotusTheme.font(13))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                            Button("Thử lại") {
                                player.play(item, pushPrevious: false)
                            }
                            .font(LotusTheme.font(13, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(LotusTheme.accent, in: Capsule())
                        }
                        .padding()
                        .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
                    }
                }

                // Dedicated Quick Control Bar: Previous Video, Seek, Play/Pause, Next Video, FULLSCREEN
                watchControlBar

                // Scrollable Video Details + Chapters + Up Next
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        videoMetadataSection
                        actionPillsRow
                        chaptersSection
                        upNextSection
                    }
                    .padding(14)
                    .padding(.bottom, 40)
                }
            }
        }
        .sheet(isPresented: $showPlaylistPicker) {
            PlaylistPickerSheet(item: player.currentItem ?? item)
                .environmentObject(library)
        }
    }

    private var watchControlBar: some View {
        VStack(spacing: 8) {
            // Seek Slider
            let dur = max(player.duration, 1)
            HStack(spacing: 8) {
                Text(TimeFormatting.formatSeconds(isDraggingSlider ? sliderTime : player.currentTime))
                    .font(LotusTheme.font(11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .monospacedDigit()

                Slider(
                    value: Binding(
                        get: { isDraggingSlider ? sliderTime : player.currentTime },
                        set: { val in
                            isDraggingSlider = true
                            sliderTime = val
                        }
                    ),
                    in: 0...dur,
                    onEditingChanged: { editing in
                        if !editing {
                            player.seek(to: sliderTime)
                            isDraggingSlider = false
                        }
                    }
                )
                .tint(LotusTheme.accent)

                Text(TimeFormatting.formatSeconds(player.duration))
                    .font(LotusTheme.font(11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .monospacedDigit()
            }

            // Playback + Previous Video + Next Video + Fullscreen Buttons
            HStack(spacing: 10) {
                Button {
                    player.playPrevious()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "backward.end.fill")
                        Text("Video trước")
                            .font(LotusTheme.font(12, weight: .semibold))
                    }
                    .foregroundStyle(player.canGoPrevious ? .white : .white.opacity(0.35))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.12), in: Capsule())
                }
                .disabled(!player.canGoPrevious)

                Button {
                    player.seekBy(-10)
                } label: {
                    Image(systemName: "gobackward.10")
                        .font(.system(size: 16))
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(Color.white.opacity(0.1), in: Circle())
                }

                Button {
                    player.togglePlayPause()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(11)
                        .background(LotusTheme.accent, in: Circle())
                }

                Button {
                    player.seekBy(10)
                } label: {
                    Image(systemName: "goforward.10")
                        .font(.system(size: 16))
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(Color.white.opacity(0.1), in: Circle())
                }

                Button {
                    player.playNext()
                } label: {
                    HStack(spacing: 4) {
                        Text("Tiếp")
                            .font(LotusTheme.font(12, weight: .semibold))
                        Image(systemName: "forward.end.fill")
                    }
                    .foregroundStyle(player.canGoNext ? .white : .white.opacity(0.35))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.12), in: Capsule())
                }
                .disabled(!player.canGoNext)

                Spacer()

                Button {
                    player.toggleFullscreen()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                        Text("Phóng to")
                            .font(LotusTheme.font(12, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(LotusTheme.accent.opacity(0.85), in: Capsule())
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.45))
    }

    private var videoMetadataSection: some View {
        let active = player.currentItem ?? item
        return VStack(alignment: .leading, spacing: 8) {
            Text(active.title)
                .font(LotusTheme.font(16, weight: .bold))
                .foregroundStyle(.white)

            HStack {
                Button {
                    if !active.channelId.isEmpty {
                        onOpenChannel(active.channelId, active.channelTitle)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(active.channelTitle.isEmpty ? "Kênh YouTube" : active.channelTitle)
                            .font(LotusTheme.font(14, weight: .semibold))
                            .foregroundStyle(LotusTheme.accentSoft)
                        if !active.viewCountText.isEmpty {
                            Text(active.viewCountText)
                                .font(LotusTheme.font(12))
                                .foregroundStyle(.white.opacity(0.7))
                        }
                    }
                }
                Spacer()
                if !active.channelId.isEmpty {
                    let sub = library.isSubscribed(active.channelId)
                    Button {
                        library.toggleSubscription(channelId: active.channelId, title: active.channelTitle)
                    } label: {
                        Text(sub ? "Đã đăng ký" : "Đăng ký")
                            .font(LotusTheme.font(13, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(sub ? Color.white.opacity(0.18) : LotusTheme.accent, in: Capsule())
                    }
                }
            }
        }
        .padding(12)
        .background(LotusTheme.cardBG, in: RoundedRectangle(cornerRadius: 16))
    }

    private var actionPillsRow: some View {
        let active = player.currentItem ?? item
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                let liked = library.isLiked(active.id)
                Button {
                    library.toggleLike(active)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                        if let d = player.detail, d.likeCount > 0 {
                            Text(TimeFormatting.formatCount(d.likeCount))
                        } else {
                            Text("Thích")
                        }
                        if settings.showDislikes, let d = player.detail, d.dislikeCount > 0 {
                            Text("| 👎 \(TimeFormatting.formatCount(d.dislikeCount))")
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    .font(LotusTheme.font(12, weight: .semibold))
                    .foregroundStyle(liked ? LotusTheme.accentSoft : .white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.12), in: Capsule())
                }

                let savedLater = library.isInWatchLater(active.id)
                Button {
                    library.toggleWatchLater(active)
                } label: {
                    Label(savedLater ? "Đã lưu Xem sau" : "Xem sau", systemImage: savedLater ? "checkmark" : "clock")
                        .font(LotusTheme.font(12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.12), in: Capsule())
                }

                Button {
                    showPlaylistPicker = true
                } label: {
                    Label("Lưu playlist", systemImage: "plus.rectangle.on.folder")
                        .font(LotusTheme.font(12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.12), in: Capsule())
                }

                Menu {
                    ForEach([Float(0.75), 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                        Button("\(String(format: "%.2gx", rate))") {
                            player.setRate(rate)
                        }
                    }
                } label: {
                    Label("\(String(format: "%.2gx", player.selectedRate))", systemImage: "speedometer")
                        .font(LotusTheme.font(12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.12), in: Capsule())
                }

                if let streams = player.detail?.streams, !streams.isEmpty {
                    Menu {
                        ForEach(streams) { st in
                            Button(st.label) {
                                player.switchStream(st)
                            }
                        }
                    } label: {
                        let currentLabel = streams.first(where: { $0.id == player.selectedStreamId })?.label ?? "Auto"
                        Label(currentLabel, systemImage: "slider.horizontal.3")
                            .font(LotusTheme.font(12, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var chaptersSection: some View {
        if let chapters = player.detail?.chapters, !chapters.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Phân đoạn video")
                    .font(LotusTheme.font(14, weight: .bold))
                    .foregroundStyle(.white)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(chapters) { ch in
                            Button {
                                player.seek(to: ch.startSeconds)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(TimeFormatting.formatSeconds(ch.startSeconds))
                                        .font(LotusTheme.font(11, weight: .bold))
                                        .foregroundStyle(LotusTheme.accentSoft)
                                    Text(ch.title)
                                        .font(LotusTheme.font(12))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    }
                }
            }
        }
    }

    private var upNextSection: some View {
        let queue = player.upNext.isEmpty ? (player.detail?.related ?? []) : player.upNext
        return VStack(alignment: .leading, spacing: 10) {
            Text("Video tiếp theo")
                .font(LotusTheme.font(15, weight: .bold))
                .foregroundStyle(.white)

            ForEach(queue) { nextItem in
                VideoCardRow(item: nextItem) {
                    player.play(nextItem)
                } onOpenChannel: {
                    if !nextItem.channelId.isEmpty {
                        onOpenChannel(nextItem.channelId, nextItem.channelTitle)
                    }
                }
            }
        }
    }
}

// MARK: - Dedicated Fullscreen Video Modal (Landscape + Previous/Next + Shrink)

struct FullscreenVideoView: View {
    @EnvironmentObject var player: PlayerManager
    @State private var showOverlay = true

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VideoSurface(player: player.player, showsPlaybackControls: true)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation {
                        showOverlay.toggle()
                    }
                }

            if showOverlay {
                VStack {
                    HStack(spacing: 12) {
                        Button {
                            player.exitFullscreen()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.down.right.and.arrow.up.left")
                                Text("Thu nhỏ")
                                    .font(LotusTheme.font(13, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.black.opacity(0.65), in: Capsule())
                        }

                        if let title = player.currentItem?.title {
                            Text(title)
                                .font(LotusTheme.font(13, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }

                        Spacer()

                        Button {
                            player.playPrevious()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "backward.end.fill")
                                Text("Video trước")
                                    .font(LotusTheme.font(12, weight: .semibold))
                            }
                            .foregroundStyle(player.canGoPrevious ? .white : .white.opacity(0.35))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color.black.opacity(0.65), in: Capsule())
                        }
                        .disabled(!player.canGoPrevious)

                        Button {
                            player.playNext()
                        } label: {
                            HStack(spacing: 4) {
                                Text("Tiếp")
                                    .font(LotusTheme.font(12, weight: .semibold))
                                Image(systemName: "forward.end.fill")
                            }
                            .foregroundStyle(player.canGoNext ? .white : .white.opacity(0.35))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color.black.opacity(0.65), in: Capsule())
                        }
                        .disabled(!player.canGoNext)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)

                    Spacer()
                }
            }
        }
        .statusBarHidden(true)
    }
}

struct PlaylistPickerSheet: View {
    @EnvironmentObject var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let item: MediaItem
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Tạo playlist mới") {
                    HStack {
                        TextField("Tên playlist", text: $newName)
                        Button("Tạo") {
                            library.createPlaylist(title: newName, initialItem: item)
                            newName = ""
                            dismiss()
                        }
                        .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                Section("Chọn playlist có sẵn") {
                    ForEach(library.playlists) { pl in
                        Button(pl.title) {
                            library.add(item, toPlaylist: pl.id)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("Lưu vào playlist")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}
