import AVFoundation
import AVKit
import Combine
import SwiftUI
import UIKit

@MainActor
final class PlayerManager: ObservableObject {
    let player = AVPlayer()

    @Published var currentItem: MediaItem?
    @Published var detail: VideoDetail?
    @Published var upNext: [MediaItem] = []
    @Published var previousStack: [MediaItem] = []

    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var isPlaying: Bool = false
    @Published var isWatchExpanded: Bool = false
    @Published var isFullscreen: Bool = false

    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var selectedRate: Float = 1.0
    @Published var selectedStreamId: String = "hls"
    @Published var sponsorSegments: [SponsorSegment] = []

    weak var library: LibraryStore?
    weak var settings: AppSettings?

    private var timeObserver: Any?
    private var endObserver: Any?
    private var rateCancellable: AnyCancellable?
    private var loadTask: Task<Void, Never>?
    private var skippedSegmentIds = Set<String>()

    var canGoPrevious: Bool { !previousStack.isEmpty }
    var canGoNext: Bool { !upNext.isEmpty || !(detail?.related.isEmpty ?? true) }

    init() {
        configureAudioSession()
        attachObservers()
    }

    deinit {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay])
        try? session.setActive(true)
    }

    private func attachObservers() {
        let interval = CMTime(seconds: 0.4, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cmTime in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let sec = cmTime.seconds
                if sec.isFinite, sec >= 0 {
                    self.currentTime = sec
                }
                if let itemDur = self.player.currentItem?.duration.seconds, itemDur.isFinite, itemDur > 0 {
                    self.duration = itemDur
                }
                self.checkSponsorSkip(at: sec)
                if let vid = self.currentItem?.id, Int(sec) % 4 == 0 {
                    self.library?.updatePosition(videoId: vid, position: sec)
                }
            }
        }

        rateCancellable = player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                self?.isPlaying = (status == .playing)
            }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.settings?.autoPlayNext ?? true {
                    self.playNext()
                }
            }
        }
    }

    // MARK: - Playback Control & Queue Navigation

    func play(_ item: MediaItem, pushPrevious: Bool = true, expand: Bool = true) {
        if pushPrevious, let old = currentItem, old.id != item.id {
            previousStack.append(old)
            if previousStack.count > 40 {
                previousStack.removeFirst()
            }
        }
        startPlayback(item: item, expand: expand)
    }

    func playPrevious() {
        guard let prev = previousStack.popLast() else { return }
        if let curr = currentItem, curr.id != prev.id {
            upNext.removeAll { $0.id == curr.id }
            upNext.insert(curr, at: 0)
        }
        startPlayback(item: prev, expand: true)
    }

    func playNext() {
        var nextItem: MediaItem?
        if !upNext.isEmpty {
            nextItem = upNext.removeFirst()
        } else if let related = detail?.related.first(where: { $0.id != currentItem?.id }) {
            nextItem = related
        }
        guard let target = nextItem else { return }
        if let curr = currentItem, curr.id != target.id {
            previousStack.append(curr)
            if previousStack.count > 40 {
                previousStack.removeFirst()
            }
        }
        startPlayback(item: target, expand: true)
    }

    func enqueueNext(_ item: MediaItem) {
        upNext.removeAll { $0.id == item.id }
        upNext.insert(item, at: 0)
    }

    private func startPlayback(item: MediaItem, expand: Bool) {
        loadTask?.cancel()
        currentItem = item
        if expand {
            isWatchExpanded = true
        }
        isLoading = true
        errorMessage = nil
        currentTime = 0
        duration = item.durationSeconds
        skippedSegmentIds.removeAll()
        sponsorSegments = []

        player.pause()
        player.replaceCurrentItem(with: nil)

        library?.recordHistory(item, position: 0)

        loadTask = Task { [weak self] in
            guard let self else { return }
            async let detailTask = InnertubeService.shared.fetchWatchData(videoId: item.id, fallbackItem: item)
            async let sponsorTask = InnertubeService.shared.fetchSponsorSegments(videoId: item.id)

            let fetchedDetail = await detailTask
            let fetchedSponsors = await sponsorTask
            guard !Task.isCancelled else { return }

            guard let detail = fetchedDetail else {
                self.isLoading = false
                self.errorMessage = "Không tải được luồng phát video. Vui lòng thử lại hoặc chọn video khác."
                return
            }

            self.detail = detail
            self.currentItem = detail.item
            self.sponsorSegments = fetchedSponsors

            if self.upNext.isEmpty {
                self.upNext = Array(detail.related.prefix(15))
            }

            let chosen = self.pickPreferredStream(from: detail.streams)
            guard let stream = chosen, let streamURL = URL(string: stream.url) else {
                self.isLoading = false
                self.errorMessage = "Không tìm thấy định dạng phát phù hợp cho iOS."
                return
            }
            self.selectedStreamId = stream.id

            let asset = AVURLAsset(url: streamURL)
            let playerItem = AVPlayerItem(asset: asset)
            playerItem.preferredForwardBufferDuration = 8
            self.player.replaceCurrentItem(with: playerItem)

            // Guarantee start from 0:00 unless user explicitly turned on Resume Position
            let resumeEnabled = self.settings?.resumePosition ?? false
            let savedPos = resumeEnabled ? (self.library?.savedPosition(for: item.id) ?? 0) : 0
            let startPos = (savedPos > 3 && savedPos + 5 < detail.item.durationSeconds) ? savedPos : 0
            await self.player.seek(to: CMTime(seconds: startPos, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)

            let rate = Float(self.settings?.defaultRate ?? 1.0)
            self.selectedRate = rate
            self.player.playImmediately(atRate: rate)
            self.isLoading = false
        }
    }

    private func pickPreferredStream(from streams: [StreamChoice]) -> StreamChoice? {
        if let hls = streams.first(where: { $0.isHLS }) {
            return hls
        }
        let target = settings?.preferredQuality ?? 1080
        return streams.min(by: { abs($0.height - target) < abs($1.height - target) }) ?? streams.first
    }

    func switchStream(_ choice: StreamChoice) {
        guard let url = URL(string: choice.url) else { return }
        let resumeAt = currentTime
        selectedStreamId = choice.id
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        player.seek(to: CMTime(seconds: resumeAt, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.player.playImmediately(atRate: self.selectedRate)
            }
        }
    }

    func togglePlayPause() {
        if isPlaying {
            player.pause()
        } else {
            player.playImmediately(atRate: selectedRate)
        }
    }

    func seek(to seconds: Double) {
        let clamped = max(0, min(seconds, max(duration, seconds)))
        currentTime = clamped
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func seekBy(_ delta: Double) {
        seek(to: currentTime + delta)
    }

    func setRate(_ rate: Float) {
        selectedRate = rate
        if isPlaying {
            player.rate = rate
        }
    }

    func closePlayer() {
        loadTask?.cancel()
        player.pause()
        player.replaceCurrentItem(with: nil)
        exitFullscreen()
        isWatchExpanded = false
        currentItem = nil
        detail = nil
        errorMessage = nil
    }

    // MARK: - Fullscreen Orientation Control

    func toggleFullscreen() {
        if isFullscreen {
            exitFullscreen()
        } else {
            enterFullscreen()
        }
    }

    func enterFullscreen() {
        isFullscreen = true
        updateInterfaceOrientation(.landscapeRight)
    }

    func exitFullscreen() {
        guard isFullscreen else { return }
        isFullscreen = false
        updateInterfaceOrientation(.portrait)
    }

    private func updateInterfaceOrientation(_ mask: UIInterfaceOrientationMask) {
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first else { return }
        let prefs = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: mask)
        windowScene.requestGeometryUpdate(prefs) { _ in }
    }

    private func checkSponsorSkip(at sec: Double) {
        guard settings?.sponsorBlockEnabled ?? true else { return }
        for seg in sponsorSegments {
            // Skip only segments starting >= 1.5s so video starts smoothly at 0:00
            guard seg.start >= 1.5, !skippedSegmentIds.contains(seg.id) else { continue }
            if sec >= seg.start && sec < seg.end - 0.5 {
                skippedSegmentIds.insert(seg.id)
                seek(to: seg.end)
                break
            }
        }
    }
}

struct VideoSurface: UIViewControllerRepresentable {
    let player: AVPlayer
    var showsPlaybackControls: Bool = true
    var videoGravity: AVLayerVideoGravity = .resizeAspect

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = showsPlaybackControls
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.videoGravity = videoGravity
        controller.entersFullScreenWhenPlaybackBegins = false
        controller.exitsFullScreenWhenPlaybackEnds = false
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if uiViewController.player !== player {
            uiViewController.player = player
        }
        uiViewController.showsPlaybackControls = showsPlaybackControls
        uiViewController.videoGravity = videoGravity
    }
}
