import CryptoKit
import Foundation

final class InnertubeService {
    static let shared = InnertubeService()

    private let session: URLSession
    private let webContext: [String: Any] = [
        "client": [
            "clientName": "WEB",
            "clientVersion": "2.20250410.01.00",
            "hl": "vi",
            "gl": "VN"
        ]
    ]
    private let iosContext: [String: Any] = [
        "client": [
            "clientName": "IOS",
            "clientVersion": "20.10.4",
            "deviceMake": "Apple",
            "deviceModel": "iPhone16,2",
            "osName": "iOS",
            "osVersion": "18.3.2",
            "hl": "vi",
            "gl": "VN"
        ]
    ]

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 30
        cfg.waitsForConnectivity = true
        self.session = URLSession(configuration: cfg)
    }

    // MARK: - Generic JSON POST

    private func postJSON(endpoint: String, body: [String: Any], userAgent: String) async throws -> [String: Any] {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/\(endpoint)?prettyPrint=false") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, _) = try await session.data(for: req)
        let obj = try JSONSerialization.jsonObject(with: data)
        return (obj as? [String: Any]) ?? [:]
    }

    private let webUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36"
    private let iosUA = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X; vi_VN)"

    // MARK: - Home & Personalized Taste Recommendations (Weighted [3, 2, 1, 1])

    func fetchHomeFeed(tasteCategories: [(category: TasteCategory, score: Double)], recentQueries: [String]) async -> [MediaItem] {
        // If device taste profile has preferences, build personalized queries with [3, 2, 1, 1] quotas
        let topCats = tasteCategories
        if !topCats.isEmpty {
            let weights = [3, 2, 1, 1]
            var tasks: [(String, Int)] = []
            for (idx, entry) in topCats.prefix(3).enumerated() {
                let quota = idx < weights.count ? weights[idx] : 1
                let query = entry.category.seedQueries.randomElement() ?? entry.category.displayName
                tasks.append((query, quota * 5))
            }
            if let recent = recentQueries.first, !recent.isEmpty {
                tasks.append((recent, 5))
            }

            var buckets: [[MediaItem]] = []
            await withTaskGroup(of: (Int, [MediaItem]).self) { group in
                for (index, task) in tasks.enumerated() {
                    group.addTask {
                        let items = await self.search(query: task.0)
                        return (index, Array(items.prefix(task.1)))
                    }
                }
                var temp: [Int: [MediaItem]] = [:]
                for await (idx, items) in group {
                    temp[idx] = items
                }
                for idx in tasks.indices {
                    buckets.append(temp[idx] ?? [])
                }
            }

            // Interleave buckets cleanly and append general trending
            var merged: [MediaItem] = []
            var seen = Set<String>()
            let maxCount = buckets.map(\.count).max() ?? 0
            for i in 0..<maxCount {
                for bucket in buckets where i < bucket.count {
                    let item = bucket[i]
                    if !item.isShort && seen.insert(item.id).inserted {
                        merged.append(item)
                    }
                }
            }
            if merged.count >= 12 {
                return merged
            }
            let general = await fetchGeneralHomeBrowse()
            for item in general where seen.insert(item.id).inserted {
                merged.append(item)
            }
            return merged
        }

        return await fetchGeneralHomeBrowse()
    }

    private func fetchGeneralHomeBrowse() async -> [MediaItem] {
        do {
            let json = try await postJSON(
                endpoint: "browse",
                body: ["context": webContext, "browseId": "FEwhat_to_watch"],
                userAgent: webUA
            )
            var found: [MediaItem] = []
            extractRenderers(from: json, into: &found)
            let filtered = deduplicate(found.filter { !$0.isShort })
            if !filtered.isEmpty {
                return filtered
            }
        } catch {}

        // Clean fallback search so Home is never empty
        return await search(query: "nhạc chill việt nam mới nhất")
    }

    // MARK: - Search & Suggest

    func search(query: String) async -> [MediaItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        do {
            let json = try await postJSON(
                endpoint: "search",
                body: ["context": webContext, "query": trimmed],
                userAgent: webUA
            )
            var found: [MediaItem] = []
            extractRenderers(from: json, into: &found)
            return deduplicate(found)
        } catch {
            return []
        }
    }

    func fetchSuggestions(query: String) async -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://suggestqueries-clients6.youtube.com/complete/search?client=youtube&ds=yt&hl=vi&gl=VN&q=\(encoded)") else {
            return []
        }
        do {
            let (data, _) = try await session.data(from: url)
            guard let text = String(data: data, encoding: .utf8),
                  let start = text.firstIndex(of: "("),
                  let end = text.lastIndex(of: ")"),
                  start < end else { return [] }
            let jsonSlice = String(text[text.index(after: start)..<end])
            guard let jsonData = jsonSlice.data(using: .utf8),
                  let arr = try JSONSerialization.jsonObject(with: jsonData) as? [Any],
                  arr.count > 1,
                  let suggestionsArr = arr[1] as? [[Any]] else { return [] }
            return suggestionsArr.compactMap { $0.first as? String }
        } catch {
            return []
        }
    }

    // MARK: - Shorts

    func fetchShorts() async -> [MediaItem] {
        let queries = ["youtube shorts vietnam trending", "shorts nhạc hay triệu view", "shorts hài vui nhộn"]
        var items: [MediaItem] = []
        for q in queries.prefix(2) {
            let res = await search(query: q)
            for var item in res {
                if item.durationSeconds > 0 && item.durationSeconds <= 95 {
                    item.isShort = true
                    items.append(item)
                } else if item.isShort {
                    items.append(item)
                }
            }
        }
        if items.isEmpty {
            items = await search(query: "#shorts").map { item in
                var copy = item
                copy.isShort = true
                return copy
            }
        }
        return deduplicate(items)
    }

    // MARK: - Watch Data (IOS Stream + WEB Metadata + RYD)

    func fetchWatchData(videoId: String, fallbackItem: MediaItem?) async -> VideoDetail? {
        async let iosPlayerTask = fetchIOSPlayer(videoId: videoId)
        async let webNextTask = fetchWebNext(videoId: videoId)
        async let rydTask = fetchRYD(videoId: videoId)

        let iosJson = await iosPlayerTask
        let nextJson = await webNextTask
        let ryd = await rydTask

        let streaming = iosJson["streamingData"] as? [String: Any] ?? [:]
        let hlsStr = streaming["hlsManifestUrl"] as? String
        let hlsURL = hlsStr.flatMap { URL(string: $0) }

        var streams: [StreamChoice] = []
        if let hlsStr {
            streams.append(StreamChoice(id: "hls", label: "Auto (HLS)", url: hlsStr, isHLS: true, height: 1080))
        }

        let formats = (streaming["formats"] as? [[String: Any]]) ?? []
        for fmt in formats {
            guard let urlStr = fmt["url"] as? String else { continue }
            let qualityLabel = (fmt["qualityLabel"] as? String) ?? "\((fmt["height"] as? Int) ?? 360)p"
            let height = (fmt["height"] as? Int) ?? 360
            let itag = (fmt["itag"] as? Int) ?? height
            streams.append(StreamChoice(id: "fmt-\(itag)", label: qualityLabel, url: urlStr, isHLS: false, height: height))
        }
        streams.sort { lhs, rhs in
            if lhs.isHLS != rhs.isHLS { return lhs.isHLS }
            return lhs.height > rhs.height
        }

        let videoDetails = iosJson["videoDetails"] as? [String: Any] ?? [:]
        let title = (videoDetails["title"] as? String) ?? fallbackItem?.title ?? "Video"
        let channelTitle = (videoDetails["author"] as? String) ?? fallbackItem?.channelTitle ?? ""
        let channelId = (videoDetails["channelId"] as? String) ?? fallbackItem?.channelId ?? ""
        let lengthSec = Double(videoDetails["lengthSeconds"] as? String ?? "") ?? fallbackItem?.durationSeconds ?? 0
        let desc = (videoDetails["shortDescription"] as? String) ?? ""
        let isLive = (videoDetails["isLiveContent"] as? Bool) ?? fallbackItem?.isLive ?? false

        var item = MediaItem(
            id: videoId,
            title: title,
            channelTitle: channelTitle,
            channelId: channelId,
            thumbnailURL: "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg",
            durationText: lengthSec > 0 ? TimeFormatting.formatSeconds(lengthSec) : (fallbackItem?.durationText ?? ""),
            durationSeconds: lengthSec,
            viewCountText: fallbackItem?.viewCountText ?? "",
            publishedText: fallbackItem?.publishedText ?? "",
            isShort: fallbackItem?.isShort ?? false,
            isLive: isLive
        )

        var related: [MediaItem] = []
        extractRenderers(from: nextJson, into: &related)
        related = deduplicate(related.filter { $0.id != videoId })

        if item.viewCountText.isEmpty, let viewStr = extractPrimaryViewCount(from: nextJson) {
            item.viewCountText = viewStr
        }

        let chapters = parseChapters(from: desc)

        guard hlsURL != nil || !streams.isEmpty else { return nil }
        return VideoDetail(
            item: item,
            descriptionText: desc,
            likeCount: ryd.likes,
            dislikeCount: ryd.dislikes,
            hlsURL: hlsURL,
            streams: streams,
            related: related,
            chapters: chapters
        )
    }

    private func fetchIOSPlayer(videoId: String) async -> [String: Any] {
        do {
            return try await postJSON(
                endpoint: "player",
                body: [
                    "context": iosContext,
                    "videoId": videoId,
                    "contentCheckOk": true,
                    "racyCheckOk": true
                ],
                userAgent: iosUA
            )
        } catch {
            return [:]
        }
    }

    private func fetchWebNext(videoId: String) async -> [String: Any] {
        do {
            return try await postJSON(
                endpoint: "next",
                body: ["context": webContext, "videoId": videoId],
                userAgent: webUA
            )
        } catch {
            return [:]
        }
    }

    // MARK: - Return YouTube Dislike & SponsorBlock

    private func fetchRYD(videoId: String) async -> (likes: Int, dislikes: Int) {
        guard let url = URL(string: "https://returnyoutubedislikeapi.com/votes?videoId=\(videoId)") else {
            return (0, 0)
        }
        do {
            let (data, _) = try await session.data(from: url)
            if let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let likes = obj["likes"] as? Int ?? 0
                let dislikes = obj["dislikes"] as? Int ?? 0
                return (likes, dislikes)
            }
        } catch {}
        return (0, 0)
    }

    func fetchSponsorSegments(videoId: String) async -> [SponsorSegment] {
        let digest = SHA256.hash(data: Data(videoId.utf8))
        let hexPrefix = digest.map { String(format: "%02x", $0) }.joined().prefix(4)
        let categories = "[\"sponsor\",\"selfpromo\",\"interaction\",\"intro\",\"outro\"]"
        guard let catEnc = categories.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://sponsor.ajay.app/api/skipSegments/\(hexPrefix)?categories=\(catEnc)") else {
            return []
        }
        do {
            let (data, _) = try await session.data(from: url)
            guard let videos = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
            for entry in videos where (entry["videoID"] as? String) == videoId {
                let segs = entry["segments"] as? [[String: Any]] ?? []
                return segs.compactMap { seg -> SponsorSegment? in
                    guard let times = seg["segment"] as? [Double], times.count == 2 else { return nil }
                    let uuid = (seg["UUID"] as? String) ?? UUID().uuidString
                    let cat = (seg["category"] as? String) ?? "sponsor"
                    return SponsorSegment(id: uuid, start: times[0], end: times[1], category: cat)
                }
            }
        } catch {}
        return []
    }

    // MARK: - Channel & RSS Subscriptions

    func fetchChannel(channelId: String) async -> ChannelInfo? {
        guard !channelId.isEmpty else { return nil }
        do {
            let json = try await postJSON(
                endpoint: "browse",
                body: ["context": webContext, "browseId": channelId],
                userAgent: webUA
            )
            var videos: [MediaItem] = []
            extractRenderers(from: json, into: &videos)
            let header = (json["header"] as? [String: Any])?["c4TabbedHeaderRenderer"] as? [String: Any]
            let pageHeader = (((json["header"] as? [String: Any])?["pageHeaderRenderer"] as? [String: Any])?["content"] as? [String: Any])?["pageHeaderViewModel"] as? [String: Any]

            let title = (header?["title"] as? String)
                ?? ((pageHeader?["title"] as? [String: Any])?["dynamicTextViewModel"] as? [String: Any])?["text"] as? String
                ?? "Kênh YouTube"
            let subCount = textFromRuns(header?["subscriberCountText"])
            let avatarURL = extractBestThumbnail(header?["avatar"]) ?? ""
            let bannerURL = extractBestThumbnail(header?["banner"]) ?? ""

            let dedup = deduplicate(videos).map { item -> MediaItem in
                var copy = item
                if copy.channelTitle.isEmpty { copy.channelTitle = title }
                if copy.channelId.isEmpty { copy.channelId = channelId }
                return copy
            }
            return ChannelInfo(
                id: channelId,
                title: title,
                avatarURL: avatarURL,
                bannerURL: bannerURL,
                subscriberCountText: subCount,
                descriptionText: "",
                videos: dedup.filter { !$0.isShort },
                shorts: dedup.filter { $0.isShort }
            )
        } catch {
            return nil
        }
    }

    func fetchSubscriptionFeed(channels: [SubscribedChannel]) async -> [MediaItem] {
        guard !channels.isEmpty else { return [] }
        var all: [MediaItem] = []
        await withTaskGroup(of: [MediaItem].self) { group in
            for ch in channels.prefix(20) {
                group.addTask {
                    await self.fetchRSSFeed(channel: ch)
                }
            }
            for await items in group {
                all.append(contentsOf: items)
            }
        }
        return deduplicate(all)
    }

    private func fetchRSSFeed(channel: SubscribedChannel) async -> [MediaItem] {
        guard let url = URL(string: "https://www.youtube.com/feeds/videos.xml?channel_id=\(channel.id)") else {
            return []
        }
        do {
            let (data, _) = try await session.data(from: url)
            let parser = YouTubeRSSParser(channel: channel)
            return parser.parse(data: data)
        } catch {
            return []
        }
    }

    // MARK: - Recursive Renderer Extraction

    private func extractRenderers(from node: Any, into items: inout [MediaItem]) {
        if let dict = node as? [String: Any] {
            if let vr = dict["videoRenderer"] as? [String: Any], let item = parseVideoRenderer(vr) {
                items.append(item)
            } else if let cr = dict["compactVideoRenderer"] as? [String: Any], let item = parseVideoRenderer(cr) {
                items.append(item)
            } else if let gr = dict["gridVideoRenderer"] as? [String: Any], let item = parseVideoRenderer(gr) {
                items.append(item)
            } else if let sr = dict["reelItemRenderer"] as? [String: Any], let item = parseReelRenderer(sr) {
                items.append(item)
            } else if let lvm = dict["lockupViewModel"] as? [String: Any], let item = parseLockupViewModel(lvm) {
                items.append(item)
            }
            for value in dict.values {
                extractRenderers(from: value, into: &items)
            }
        } else if let arr = node as? [Any] {
            for elem in arr {
                extractRenderers(from: elem, into: &items)
            }
        }
    }

    private func parseVideoRenderer(_ vr: [String: Any]) -> MediaItem? {
        guard let videoId = vr["videoId"] as? String, !videoId.isEmpty else { return nil }
        let title = textFromRuns(vr["title"])
        guard !title.isEmpty else { return nil }

        let ownerRuns = ((vr["ownerText"] ?? vr["longBylineText"] ?? vr["shortBylineText"]) as? [String: Any])?["runs"] as? [[String: Any]]
        let channelTitle = (ownerRuns?.first?["text"] as? String) ?? ""
        let channelId = (((ownerRuns?.first?["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String) ?? ""

        let durationText = textFromRuns(vr["lengthText"])
        let durationSec = TimeFormatting.parseDurationText(durationText)
        let views = textFromRuns(vr["shortViewCountText"]).isEmpty
            ? textFromRuns(vr["viewCountText"])
            : textFromRuns(vr["shortViewCountText"])
        let published = textFromRuns(vr["publishedTimeText"])
        let thumb = extractBestThumbnail(vr["thumbnail"]) ?? "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"
        let isLive = durationText.isEmpty && views.lowercased().contains("đang xem")

        return MediaItem(
            id: videoId,
            title: title,
            channelTitle: channelTitle,
            channelId: channelId,
            thumbnailURL: thumb,
            durationText: durationText,
            durationSeconds: durationSec,
            viewCountText: views,
            publishedText: published,
            isShort: false,
            isLive: isLive
        )
    }

    private func parseReelRenderer(_ rr: [String: Any]) -> MediaItem? {
        guard let videoId = rr["videoId"] as? String, !videoId.isEmpty else { return nil }
        let title = textFromRuns(rr["headline"])
        let views = textFromRuns(rr["viewCountText"])
        let thumb = extractBestThumbnail(rr["thumbnail"]) ?? "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"
        return MediaItem(
            id: videoId,
            title: title.isEmpty ? "YouTube Short" : title,
            channelTitle: "",
            channelId: "",
            thumbnailURL: thumb,
            durationText: "Short",
            durationSeconds: 45,
            viewCountText: views,
            publishedText: "",
            isShort: true,
            isLive: false
        )
    }

    private func parseLockupViewModel(_ vm: [String: Any]) -> MediaItem? {
        guard let contentId = vm["contentId"] as? String, contentId.count == 11,
              (vm["contentType"] as? String) == "LOCKUP_CONTENT_TYPE_VIDEO" else {
            return nil
        }
        let metadata = (vm["metadata"] as? [String: Any])?["lockupMetadataViewModel"] as? [String: Any]
        let title = ((metadata?["title"] as? [String: Any])?["content"] as? String) ?? ""
        guard !title.isEmpty else { return nil }

        let rows = (((metadata?["metadata"] as? [String: Any])?["contentMetadataViewModel"] as? [String: Any])?["metadataRows"] as? [[String: Any]]) ?? []
        var channelTitle = ""
        var views = ""
        var published = ""
        if let firstRow = rows.first,
           let parts = firstRow["metadataParts"] as? [[String: Any]],
           let firstText = (parts.first?["text"] as? [String: Any])?["content"] as? String {
            channelTitle = firstText
        }
        if rows.count > 1,
           let parts = rows[1]["metadataParts"] as? [[String: Any]] {
            if let v = (parts.first?["text"] as? [String: Any])?["content"] as? String { views = v }
            if parts.count > 1, let p = (parts[1]["text"] as? [String: Any])?["content"] as? String { published = p }
        }
        return MediaItem(
            id: contentId,
            title: title,
            channelTitle: channelTitle,
            channelId: "",
            thumbnailURL: "https://i.ytimg.com/vi/\(contentId)/hqdefault.jpg",
            durationText: "",
            durationSeconds: 0,
            viewCountText: views,
            publishedText: published,
            isShort: false,
            isLive: false
        )
    }

    private func extractPrimaryViewCount(from nextJson: [String: Any]) -> String? {
        let twoCol = (nextJson["contents"] as? [String: Any])?["twoColumnWatchNextResults"] as? [String: Any]
        let results = ((twoCol?["results"] as? [String: Any])?["results"] as? [String: Any])?["contents"] as? [[String: Any]] ?? []
        for r in results {
            if let primary = r["videoPrimaryInfoRenderer"] as? [String: Any] {
                let txt = textFromRuns(((primary["viewCount"] as? [String: Any])?["videoViewCountRenderer"] as? [String: Any])?["shortViewCount"])
                if !txt.isEmpty { return txt }
            }
        }
        return nil
    }

    private func textFromRuns(_ obj: Any?) -> String {
        guard let dict = obj as? [String: Any] else { return "" }
        if let simple = dict["simpleText"] as? String { return simple }
        if let runs = dict["runs"] as? [[String: Any]] {
            return runs.compactMap { $0["text"] as? String }.joined()
        }
        if let content = dict["content"] as? String { return content }
        return ""
    }

    private func extractBestThumbnail(_ obj: Any?) -> String? {
        guard let dict = obj as? [String: Any],
              let thumbs = dict["thumbnails"] as? [[String: Any]],
              let last = thumbs.last,
              let url = last["url"] as? String else { return nil }
        return url.hasPrefix("//") ? "https:\(url)" : url
    }

    private func parseChapters(from description: String) -> [VideoChapter] {
        var chapters: [VideoChapter] = []
        let pattern = #"^\s*(\d{1,2}:)?(\d{1,2}:\d{2})\s+[-–—•]?\s*(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return [] }
        let ns = description as NSString
        for match in regex.matches(in: description, range: NSRange(location: 0, length: ns.length)) {
            let hPart = match.range(at: 1).location != NSNotFound ? ns.substring(with: match.range(at: 1)) : ""
            let msPart = ns.substring(with: match.range(at: 2))
            let title = ns.substring(with: match.range(at: 3)).trimmingCharacters(in: .whitespacesAndNewlines)
            let secs = TimeFormatting.parseDurationText(hPart + msPart)
            if !title.isEmpty {
                chapters.append(VideoChapter(id: "\(Int(secs))-\(title)", title: title, startSeconds: secs))
            }
        }
        return chapters
    }

    private func deduplicate(_ items: [MediaItem]) -> [MediaItem] {
        var seen = Set<String>()
        return items.filter { seen.insert($0.id).inserted }
    }
}

private final class YouTubeRSSParser: NSObject, XMLParserDelegate {
    private let channel: SubscribedChannel
    private var items: [MediaItem] = []
    private var currentElement = ""
    private var currentTitle = ""
    private var currentVideoId = ""
    private var currentPublished = ""
    private var inEntry = false

    init(channel: SubscribedChannel) {
        self.channel = channel
    }

    func parse(data: Data) -> [MediaItem] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return items
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        currentElement = elementName
        if elementName == "entry" {
            inEntry = true
            currentTitle = ""
            currentVideoId = ""
            currentPublished = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inEntry else { return }
        switch currentElement {
        case "title": currentTitle += string
        case "yt:videoId": currentVideoId += string
        case "published": currentPublished += string
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "entry", inEntry {
            inEntry = false
            let vid = currentVideoId.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = currentTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !vid.isEmpty, !title.isEmpty {
                let pubDate = String(currentPublished.trimmingCharacters(in: .whitespacesAndNewlines).prefix(10))
                items.append(MediaItem(
                    id: vid,
                    title: title,
                    channelTitle: channel.title,
                    channelId: channel.id,
                    thumbnailURL: "https://i.ytimg.com/vi/\(vid)/hqdefault.jpg",
                    publishedText: pubDate
                ))
            }
        }
    }
}
