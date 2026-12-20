import Foundation
import SwiftUI

enum TasteCategory: String, CaseIterable, Codable, Identifiable {
    case music
    case gaming
    case tech
    case movie
    case education
    case sports
    case news
    case vlog

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .music: return "Âm nhạc"
        case .gaming: return "Gaming"
        case .tech: return "Công nghệ"
        case .movie: return "Phim & Giải trí"
        case .education: return "Kiến thức"
        case .sports: return "Thể thao"
        case .news: return "Tin tức"
        case .vlog: return "Đời sống & Vlog"
        }
    }

    var iconName: String {
        switch self {
        case .music: return "music.note.list"
        case .gaming: return "gamecontroller.fill"
        case .tech: return "cpu.fill"
        case .movie: return "film.fill"
        case .education: return "book.fill"
        case .sports: return "sportscourt.fill"
        case .news: return "newspaper.fill"
        case .vlog: return "sparkles"
        }
    }

    var seedQueries: [String] {
        switch self {
        case .music:
            return ["nhạc chill lofi việt nam mới nhất", "V-Pop acoustic remix hay nhất", "nhạc trẻ thịnh hành 2026"]
        case .gaming:
            return ["highlight liên quân mobile mới nhất", "gameplay minecraft sinh tồn", "esports valorant việt nam"]
        case .tech:
            return ["review công nghệ iphone ios mới", "thủ thuật công nghệ hay", "tin công nghệ AI mới nhất"]
        case .movie:
            return ["review phim hay mới nhất", "hài giải trí việt nam", "nhạc phim hay nhất"]
        case .education:
            return ["kiến thức thú vị khoa học", "học tiếng anh giao tiếp", "podcast phát triển bản thân"]
        case .sports:
            return ["highlight bóng đá mới nhất", "bóng đá việt nam highlight", "thể thao ngoại hạng anh"]
        case .news:
            return ["tin tức thời sự hôm nay", "bản tin 24h mới nhất", "tin nóng trong ngày"]
        case .vlog:
            return ["vlog du lịch ẩm thực việt nam", "review đồ ăn ngon sài gòn", "một ngày ở nhà chill"]
        }
    }

    fileprivate var keywords: [String] {
        switch self {
        case .music:
            return ["nhạc", "music", "lofi", "chill", "remix", "cover", "mv", "bài hát", "singer", "ca khúc", "ballad", "rap", "acoustic", "mashup", "karaoke", "bolero", "dj", "edm", "bxh", "album", "ost", "audio", "lyric"]
        case .gaming:
            return ["game", "gaming", "liên quân", "tốc chiến", "valorant", "minecraft", "pubg", "free fire", "tft", "đấu trường chân lý", "lol", "esports", "gta", "roblox", "gameplay", "stream", "highlight", "fifa", "fc online"]
        case .tech:
            return ["công nghệ", "tech", "iphone", "ipad", "ios", "android", "macbook", "laptop", "pc", "ai", "review", "unbox", "đập hộp", "chip", "camera", "app", "lập trình", "code", "software", "windows"]
        case .movie:
            return ["phim", "movie", "trailer", "review phim", "tóm tắt phim", "hài", "comedy", "show", "giải trí", "cinema", "drama", "tập", "series", "hoạt hình", "anime"]
        case .education:
            return ["kiến thức", "khoa học", "science", "học", "english", "tiếng anh", "lịch sử", "history", "podcast", "tâm lý", "kinh tế", "đọc sách", "documentary", "thiên văn", "triết học", "tutorial"]
        case .sports:
            return ["bóng đá", "football", "soccer", "highlight", "bàn thắng", "champions", "ngoại hạng", "v-league", "thể thao", "sport", "tennis", "badminton", "cầu lông", "gym", "fifa", "messi", "ronaldo"]
        case .news:
            return ["tin tức", "thời sự", "bản tin", "vtv", "news", "24h", "kinh doanh", "thế giới", "chuyển động", "phóng sự", "hôm nay"]
        case .vlog:
            return ["vlog", "ẩm thực", "food", "ăn", "nấu ăn", "cooking", "du lịch", "travel", "camping", "cuộc sống", "daily", "nhật ký", "thử thách", "challenge"]
        }
    }
}

struct TasteProfile: Codable {
    var categoryScores: [String: Double] = [:]
    var channelScores: [String: Double] = [:]
    var recentQueries: [String] = []
    var updatedAt: Date = Date()
}

final class AppSettings: ObservableObject {
    @AppStorage("lotus_resume_position") var resumePosition: Bool = false
    @AppStorage("lotus_autoplay_next") var autoPlayNext: Bool = true
    @AppStorage("lotus_sponsorblock") var sponsorBlockEnabled: Bool = true
    @AppStorage("lotus_show_dislikes") var showDislikes: Bool = true
    @AppStorage("lotus_preferred_quality") var preferredQuality: Int = 1080
    @AppStorage("lotus_default_rate") var defaultRate: Double = 1.0
    @AppStorage("lotus_wallpaper_opacity") var wallpaperOpacity: Double = 0.28
    @AppStorage("lotus_home_region") var homeRegion: String = "VN"
}

@MainActor
final class LibraryStore: ObservableObject {
    @Published var history: [HistoryEntry] = []
    @Published var liked: [MediaItem] = []
    @Published var watchLater: [MediaItem] = []
    @Published var subscriptions: [SubscribedChannel] = []
    @Published var playlists: [PlaylistRecord] = []
    @Published var taste: TasteProfile = TasteProfile()

    private struct PersistPayload: Codable {
        var history: [HistoryEntry]
        var liked: [MediaItem]
        var watchLater: [MediaItem]
        var subscriptions: [SubscribedChannel]
        var playlists: [PlaylistRecord]
        var taste: TasteProfile
    }

    private let fileURL: URL

    init() {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let dir = appSupport.appendingPathComponent("LOTUSTUBE", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("library_v1.json")
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(PersistPayload.self, from: data) else {
            return
        }
        self.history = decoded.history
        self.liked = decoded.liked
        self.watchLater = decoded.watchLater
        self.subscriptions = decoded.subscriptions
        self.playlists = decoded.playlists
        self.taste = decoded.taste
    }

    func save() {
        let payload = PersistPayload(
            history: history,
            liked: liked,
            watchLater: watchLater,
            subscriptions: subscriptions,
            playlists: playlists,
            taste: taste
        )
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }

    func isLiked(_ id: String) -> Bool {
        liked.contains { $0.id == id }
    }

    func toggleLike(_ item: MediaItem) {
        if let idx = liked.firstIndex(where: { $0.id == item.id }) {
            liked.remove(at: idx)
        } else {
            liked.insert(item, at: 0)
            boostTaste(for: item, weight: 4.0)
        }
        save()
    }

    func isInWatchLater(_ id: String) -> Bool {
        watchLater.contains { $0.id == id }
    }

    func toggleWatchLater(_ item: MediaItem) {
        if let idx = watchLater.firstIndex(where: { $0.id == item.id }) {
            watchLater.remove(at: idx)
        } else {
            watchLater.insert(item, at: 0)
            boostTaste(for: item, weight: 2.0)
        }
        save()
    }

    func isSubscribed(_ channelId: String) -> Bool {
        subscriptions.contains { $0.id == channelId }
    }

    func toggleSubscription(channelId: String, title: String, avatarURL: String = "") {
        guard !channelId.isEmpty else { return }
        if let idx = subscriptions.firstIndex(where: { $0.id == channelId }) {
            subscriptions.remove(at: idx)
        } else {
            subscriptions.insert(
                SubscribedChannel(id: channelId, title: title, avatarURL: avatarURL, subscribedAt: Date()),
                at: 0
            )
            taste.channelScores[channelId, default: 0] += 5.0
            taste.updatedAt = Date()
        }
        save()
    }

    func recordHistory(_ item: MediaItem, position: Double = 0) {
        let existingPos = history.first(where: { $0.id == item.id })?.lastPosition ?? 0
        let finalPos = position > 0 ? position : existingPos
        history.removeAll { $0.id == item.id }
        history.insert(HistoryEntry(item: item, lastPosition: finalPos, watchedAt: Date()), at: 0)
        if history.count > 120 {
            history = Array(history.prefix(120))
        }
        boostTaste(for: item, weight: 3.0)
        save()
    }

    func updatePosition(videoId: String, position: Double) {
        guard position.isFinite, position >= 0 else { return }
        if let idx = history.firstIndex(where: { $0.id == videoId }) {
            history[idx].lastPosition = position
            save()
        }
    }

    func savedPosition(for videoId: String) -> Double {
        history.first(where: { $0.id == videoId })?.lastPosition ?? 0
    }

    func clearHistory() {
        history.removeAll()
        save()
    }

    func createPlaylist(title: String, initialItem: MediaItem? = nil) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let items = initialItem.map { [$0] } ?? []
        playlists.insert(
            PlaylistRecord(id: UUID().uuidString, title: clean, items: items, createdAt: Date()),
            at: 0
        )
        save()
    }

    func add(_ item: MediaItem, toPlaylist playlistId: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistId }) else { return }
        if !playlists[idx].items.contains(where: { $0.id == item.id }) {
            playlists[idx].items.append(item)
            boostTaste(for: item, weight: 2.5)
            save()
        }
    }

    func removeFromPlaylist(playlistId: String, videoId: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistId }) else { return }
        playlists[idx].items.removeAll { $0.id == videoId }
        save()
    }

    func deletePlaylist(_ playlistId: String) {
        playlists.removeAll { $0.id == playlistId }
        save()
    }

    // MARK: - Local Device Taste Recommendations (No Login)

    func inferCategory(title: String, channel: String = "") -> TasteCategory {
        let haystack = (title + " " + channel).lowercased()
        var bestCategory: TasteCategory = .vlog
        var bestScore = 0
        for cat in TasteCategory.allCases {
            var hits = 0
            for kw in cat.keywords {
                if haystack.contains(kw) {
                    hits += kw.contains(" ") ? 2 : 1
                }
            }
            if hits > bestScore {
                bestScore = hits
                bestCategory = cat
            }
        }
        return bestScore > 0 ? bestCategory : .vlog
    }

    func recordTasteBrowse(query: String) {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let cat = inferCategory(title: clean)
        taste.categoryScores[cat.rawValue, default: 0] += 2.5
        taste.recentQueries.removeAll { $0.caseInsensitiveCompare(clean) == .orderedSame }
        taste.recentQueries.insert(clean, at: 0)
        if taste.recentQueries.count > 12 {
            taste.recentQueries = Array(taste.recentQueries.prefix(12))
        }
        taste.updatedAt = Date()
        save()
    }

    private func boostTaste(for item: MediaItem, weight: Double) {
        // Decay slightly so profile adapts smoothly over time
        for key in taste.categoryScores.keys {
            taste.categoryScores[key, default: 0] *= 0.96
        }
        let cat = inferCategory(title: item.title, channel: item.channelTitle)
        taste.categoryScores[cat.rawValue, default: 0] += weight
        if !item.channelId.isEmpty {
            taste.channelScores[item.channelId, default: 0] += weight * 0.7
        }
        taste.updatedAt = Date()
    }

    func topTasteCategories(limit: Int = 3) -> [(category: TasteCategory, score: Double)] {
        taste.categoryScores
            .compactMap { key, val -> (TasteCategory, Double)? in
                guard let cat = TasteCategory(rawValue: key), val > 0.2 else { return nil }
                return (cat, val)
            }
            .sorted { $0.1 > $1.1 }
            .prefix(limit)
            .map { ($0.0, $0.1) }
    }

    var primaryTasteCategory: TasteCategory? {
        topTasteCategories(limit: 1).first?.category
    }

    var tasteSummary: String {
        let tops = topTasteCategories(limit: 2)
        guard !tops.isEmpty else {
            return "Đang học theo thiết bị — hãy xem hoặc tìm video bạn thích"
        }
        let total = max(taste.categoryScores.values.reduce(0, +), 0.1)
        let parts = tops.map { entry -> String in
            let pct = Int(((entry.score / total) * 100.0).rounded())
            return "\(entry.category.displayName) (\(pct)%)"
        }
        return "Ưu tiên thiết bị: " + parts.joined(separator: " • ")
    }

    func resetTasteProfile() {
        taste = TasteProfile()
        save()
    }
}
