import Foundation

enum AppTab: String, CaseIterable, Identifiable {
    case home
    case shorts
    case subscriptions
    case library
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Trang chủ"
        case .shorts: return "Shorts"
        case .subscriptions: return "Kênh đăng ký"
        case .library: return "Thư viện"
        case .settings: return "Cài đặt"
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .shorts: return "bolt.fill"
        case .subscriptions: return "rectangle.stack.person.crop.fill"
        case .library: return "books.vertical.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

enum NavDestination: Hashable {
    case search(query: String)
    case channel(id: String, title: String)
    case playlist(id: String)
}

struct MediaItem: Identifiable, Codable, Hashable {
    let id: String
    var title: String
    var channelTitle: String
    var channelId: String
    var thumbnailURL: String
    var durationText: String
    var durationSeconds: Double
    var viewCountText: String
    var publishedText: String
    var isShort: Bool
    var isLive: Bool

    init(
        id: String,
        title: String,
        channelTitle: String = "",
        channelId: String = "",
        thumbnailURL: String = "",
        durationText: String = "",
        durationSeconds: Double = 0,
        viewCountText: String = "",
        publishedText: String = "",
        isShort: Bool = false,
        isLive: Bool = false
    ) {
        self.id = id
        self.title = title
        self.channelTitle = channelTitle
        self.channelId = channelId
        self.thumbnailURL = thumbnailURL.isEmpty
            ? "https://i.ytimg.com/vi/\(id)/hqdefault.jpg"
            : thumbnailURL
        self.durationText = durationText
        self.durationSeconds = durationSeconds
        self.viewCountText = viewCountText
        self.publishedText = publishedText
        self.isShort = isShort
        self.isLive = isLive
    }
}

struct StreamChoice: Identifiable, Codable, Hashable {
    let id: String
    let label: String
    let url: String
    let isHLS: Bool
    let height: Int
}

struct VideoChapter: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let startSeconds: Double
}

struct VideoDetail {
    var item: MediaItem
    var descriptionText: String
    var likeCount: Int
    var dislikeCount: Int
    var hlsURL: URL?
    var streams: [StreamChoice]
    var related: [MediaItem]
    var chapters: [VideoChapter]
}

struct ChannelInfo: Identifiable, Codable, Hashable {
    let id: String
    var title: String
    var avatarURL: String
    var bannerURL: String
    var subscriberCountText: String
    var descriptionText: String
    var videos: [MediaItem]
    var shorts: [MediaItem]
}

struct CommentItem: Identifiable, Codable, Hashable {
    let id: String
    var author: String
    var authorAvatarURL: String
    var text: String
    var publishedText: String
    var likeCountText: String
    var replyCountText: String
    var isHearted: Bool
}

struct SponsorSegment: Identifiable, Codable, Hashable {
    let id: String
    let start: Double
    let end: Double
    let category: String
}

struct HistoryEntry: Identifiable, Codable, Hashable {
    var id: String { item.id }
    var item: MediaItem
    var lastPosition: Double
    var watchedAt: Date
}

struct PlaylistRecord: Identifiable, Codable, Hashable {
    let id: String
    var title: String
    var items: [MediaItem]
    var createdAt: Date
}

struct SubscribedChannel: Identifiable, Codable, Hashable {
    let id: String
    var title: String
    var avatarURL: String
    var subscribedAt: Date
}

enum TimeFormatting {
    static func formatSeconds(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    static func parseDurationText(_ text: String) -> Double {
        let parts = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ":")
            .compactMap { Double($0) }
        switch parts.count {
        case 3: return parts[0] * 3600 + parts[1] * 60 + parts[2]
        case 2: return parts[0] * 60 + parts[1]
        case 1: return parts[0]
        default: return 0
        }
    }

    static func formatCount(_ count: Int) -> String {
        if count >= 1_000_000 {
            return String(format: "%.1f Tr", Double(count) / 1_000_000.0)
        }
        if count >= 1_000 {
            return String(format: "%.1f N", Double(count) / 1_000.0)
        }
        return "\(count)"
    }
}
