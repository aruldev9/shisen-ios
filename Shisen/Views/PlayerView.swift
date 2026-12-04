// Shisen iOS — port of Shisen Android (GPL-3.0)
// Copyright (C) 2026 Shisen contributors. See LICENSE for details.
// Ported from: android/app/src/main/java/id/shisen/app/ui/player/PlayerActivity.java
//
// Android uses Media3 ExoPlayer; iOS uses AVPlayer with a custom SwiftUI
// control overlay (ExoPlayer's UI cannot be ported). Features mirrored:
// resume prompt, auto-skip OP/ED (+ manual skip buttons), subtitle overlay
// with Smart Merge, playback speed, server switching, PiP, next episode,
// watch progress + watched marking.

import SwiftUI
import AVKit
import AVFoundation
import UniformTypeIdentifiers

// MARK: - HLS resource loader (Referer on EVERY request)
//
// AVPlayer's AVURLAssetHTTPHeaderFieldsKey only sends headers on the first
// (master playlist) request. Variant playlists and segments are fetched
// without them, and the CDNs used here return 403 without a Referer —
// verified live: hls.dramahot.top master/variant = 403 without Referer,
// 200 with `Referer: https://zokoanime.video/` (segments on
// hls1.drama1.cfd do not check it, but other CDNs do). Android does not hit
// this because ExoPlayer's OkHttpDataSource sends the headers on every
// request. The fix is a resource-loader delegate on a custom URL scheme:
// the asset URL is rewritten https -> shisen-hls, every request (master,
// variant, segments) comes back through here, is re-fetched with
// URLSession + the right Referer/Origin/User-Agent, and .m3u8 bodies are
// rewritten so absolute https URLs inside them also use the custom scheme.

final class HLSResourceLoaderDelegate: NSObject, AVAssetResourceLoaderDelegate {
    private let headers: [String: String]
    private let session: URLSession
    private var tasks: [ObjectIdentifier: URLSessionDataTask] = [:]
    private let lock = NSLock()

    init(headers: [String: String]) {
        self.headers = headers
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        self.session = URLSession(configuration: config)
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        guard var url = loadingRequest.request.url else { return false }
        // Custom scheme -> real https URL.
        if url.scheme == "shisen-hls",
           var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            comps.scheme = "https"
            guard let real = comps.url else { return false }
            url = real
        }
        var request = URLRequest(url: url)
        request.setValue(ShisenHTTPClient.userAgent, forHTTPHeaderField: "User-Agent")
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        // Byte-range requests (mp4 / seeking).
        if let dataRequest = loadingRequest.dataRequest,
           !dataRequest.requestsAllDataToEndOfResource {
            let start = dataRequest.requestedOffset
            let length = dataRequest.requestedLength
            if length > 0 {
                request.setValue("bytes=\(start)-\(start + Int64(length) - 1)",
                                 forHTTPHeaderField: "Range")
            } else if start > 0 {
                request.setValue("bytes=\(start)-", forHTTPHeaderField: "Range")
            }
        }
        let pathExtension = url.pathExtension.lowercased()
        let isPlaylist = pathExtension == "m3u8"
        let requestID = ObjectIdentifier(loadingRequest)
        let task = session.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            defer { self.removeTask(for: requestID) }
            if let error {
                loadingRequest.finishLoading(with: error)
                return
            }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  var data else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? -1
                loadingRequest.finishLoading(with: NSError(
                    domain: "shisen.hls", code: code,
                    userInfo: [NSLocalizedDescriptionKey: "HTTP \(code) untuk \(url.absoluteString)"]))
                return
            }
            // Rewrite absolute https URLs inside playlists to the custom
            // scheme so variant/segment requests also pass through here.
            if isPlaylist, let text = String(data: data, encoding: .utf8) {
                let rewritten = text
                    .replacingOccurrences(of: "https://", with: "shisen-hls://")
                    .replacingOccurrences(of: "http://", with: "shisen-hls://")
                data = Data(rewritten.utf8)
            }
            if let info = loadingRequest.contentInformationRequest {
                let mimeType = http.mimeType?.lowercased()
                let contentType: UTType
                if isPlaylist {
                    contentType = UTType(filenameExtension: "m3u8") ?? .data
                } else if ["mp4", "m4v", "m4s", "cmfv"].contains(pathExtension) {
                    contentType = UTType(filenameExtension: "mp4") ?? .data
                } else if ["ts", "mts"].contains(pathExtension)
                            || ["image/jpeg", "image/png", "image/webp", "text/html", "text/plain",
                                "text/css", "application/javascript", "text/javascript"]
                            .contains(mimeType ?? "") {
                    // Some HLS hosts return TS segments with an unrelated MIME
                    // type or extension; AVPlayer still needs the TS UTI.
                    contentType = UTType(filenameExtension: "ts") ?? .data
                } else if let mimeType, let responseType = UTType(mimeType: mimeType) {
                    contentType = responseType
                } else {
                    contentType = UTType(filenameExtension: "ts") ?? .data
                }
                info.contentType = contentType.identifier
                let rangeLength = http.value(forHTTPHeaderField: "Content-Range")?
                    .split(separator: "/").last.flatMap { Int64($0) }
                info.contentLength = isPlaylist ? Int64(data.count)
                    : rangeLength ?? (http.expectedContentLength > 0
                        ? http.expectedContentLength : Int64(data.count))
                info.isByteRangeAccessSupported = true
            }
            loadingRequest.dataRequest?.respond(with: data)
            loadingRequest.finishLoading()
        }
        lock.lock()
        tasks[requestID] = task
        lock.unlock()
        task.resume()
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        lock.lock()
        let task = tasks.removeValue(forKey: ObjectIdentifier(loadingRequest))
        lock.unlock()
        task?.cancel()
    }

    private func removeTask(for requestID: ObjectIdentifier) {
        lock.lock()
        tasks.removeValue(forKey: requestID)
        lock.unlock()
    }
}

// MARK: - View model

@MainActor
final class PlayerViewModel: ObservableObject {
    let anime: Anime
    let episodes: [Episode]
    @Published var currentIndex: Int

    let player = AVPlayer()
    let subtitleManager = SubtitleManager()
    private let store = ShisenStore.shared
    private let settings = AppSettings.shared

    @Published var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var subtitleText = ""
    @Published var showSkipIntro = false
    @Published var showSkipOutro = false
    @Published var isLoading = false
    @Published var isPreparingPlayback = false
    @Published var hasDisplayedVideoFrame = false
    @Published var errorMessage: String?
    @Published var showControls = true
    @Published var playbackSpeed: Double = 1.0
    @Published var showResumePrompt = false
    @Published var resumePositionMs: Int64 = 0
    @Published var currentServerName = ""
    @Published var pipAvailable = false

    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var pipController: AVPictureInPictureController?
    private var hlsLoader: HLSResourceLoaderDelegate?
    private var itemStatusObservation: NSKeyValueObservation?
    private var layerReadyObservation: NSKeyValueObservation?
    private var lastSaveTime: Double = 0
    private var autoSkippedInterval: String?
    private var aniSkipFetched = false
    private var hideControlsTask: Task<Void, Never>?
    private var currentSource: StreamSource?
    // Server yang sudah dicoba & gagal memutar di episode ini — dipakai
    // untuk pindah server otomatis saat item AVPlayer gagal (mis. CDN
    // diblokir di jaringan user), bukan diam di layar hitam.
    private var failedServers: Set<StreamResolver.PreferredServer> = []
    private var currentPreferredServer: StreamResolver.PreferredServer = .hianime
    // true = putar URL https langsung dengan AVPlayer native (header
    // via AVURLAssetHTTPHeaderFieldsKey), tanpa resource-loader custom.
    // Dipakai sebagai percobaan terakhir bila jalur loader gagal di
    // semua server — membedakan masalah loader vs masalah stream/CDN.
    private var useNativePlayback = false

    init(anime: Anime, episodes: [Episode], startIndex: Int) {
        self.anime = anime
        self.episodes = episodes
        self.currentIndex = startIndex
        self.playbackSpeed = settings.playbackSpeed
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            // Audio session failure is non-fatal; playback continues muted-by-policy.
        }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main) { [weak self] time in
                Task { @MainActor in self?.tick(time: time) }
            }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.playNextEpisode() }
            }
    }

    deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        hideControlsTask?.cancel()
    }

    var currentEpisode: Episode { episodes[currentIndex] }
    var hasNextEpisode: Bool { currentIndex + 1 < episodes.count }
    var hasPreviousEpisode: Bool { currentIndex > 0 }

    // MARK: - Loading

    func loadCurrentEpisode(preferredServer: StreamResolver.PreferredServer = .hianime,
                            isAutoRetry: Bool = false) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        if !isAutoRetry {
            failedServers = []
            currentPreferredServer = preferredServer
            useNativePlayback = false
        }
        isPreparingPlayback = true
        hasDisplayedVideoFrame = false
        hideControlsTask?.cancel()
        showControls = true
        saveProgress()
        subtitleManager.clearCues()
        subtitleText = ""
        aniSkipFetched = false
        do {
            // Batas 30 detik untuk mencari stream: tanpa ini, bila semua
            // tier macet, player bisa hitam + spinner selamanya tanpa
            // pesan apapun (tidak ada watchdog sebelum item dibuat).
            // Nilai disalin ke lokal dulu: closure addTask tidak boleh
            // memakai properti self secara implisit (error build #22).
            let resolveAnime = anime
            let resolveEpisode = currentEpisode
            var source = try await withThrowingTaskGroup(of: StreamSource.self) { group in
                group.addTask {
                    try await StreamResolver.resolveWithServer(
                        anime: resolveAnime, episode: resolveEpisode, preferredServer: preferredServer)
                }
                group.addTask {
                    try await Task.sleep(nanoseconds: 30_000_000_000)
                    throw NSError(domain: "shisen.stream", code: -2,
                                  userInfo: [NSLocalizedDescriptionKey:
                                                "Mencari stream lebih dari 30 detik — coba server lain dari menu Server."])
                }
                defer { group.cancelAll() }
                guard let resolved = try await group.next() else {
                    throw NSError(domain: "shisen.stream", code: -3,
                                  userInfo: [NSLocalizedDescriptionKey: "Tidak ada stream yang ditemukan."])
                }
                return resolved
            }
            // AniSkip enrichment when the stream did not carry intro/outro.
            await AniSkipClient.enrichIfNeeded(
                source: &source, malId: anime.idMal, episodeNumber: currentEpisode.number,
                durationSeconds: duration)
            currentSource = source
            currentServerName = source.server
            guard !source.url.isEmpty, let streamURL = URL(string: source.url) else {
                throw NSError(domain: "shisen.stream", code: -10,
                              userInfo: [NSLocalizedDescriptionKey:
                                            "URL stream kosong / tidak valid dari server \(source.server)"])
            }
            // Headers for every HLS request (see HLSResourceLoaderDelegate).
            // Fill in a Referer/Origin when the source did not carry one,
            // the way Android's startExoPlayback does.
            var headers = source.headers
            let host = streamURL.host ?? ""
            if headers["Referer"] == nil || headers["Referer"]!.isEmpty {
                headers["Referer"] = NetworkConfig.resolveAppropriateReferer(
                    host: host, provider: source.provider, fullURL: source.url)
            }
            if headers["Origin"] == nil || headers["Origin"]!.isEmpty,
               let referer = headers["Referer"] {
                headers["Origin"] = referer.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            }
            let item: AVPlayerItem
            if useNativePlayback || !source.isHls {
                // Progressive sources should stay on AVPlayer's native URL path.
                let nativeAsset = AVURLAsset(url: streamURL,
                                             options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
                item = AVPlayerItem(asset: nativeAsset)
            } else {
                // Custom scheme so the resource loader sees every request.
                var assetURL = streamURL
                if var comps = URLComponents(url: streamURL, resolvingAgainstBaseURL: false) {
                    comps.scheme = "shisen-hls"
                    if let rewritten = comps.url { assetURL = rewritten }
                }
                let loader = HLSResourceLoaderDelegate(headers: headers)
                hlsLoader = loader
                let asset = AVURLAsset(url: assetURL)
                asset.resourceLoader.setDelegate(loader, queue: DispatchQueue(label: "shisen.hls-loader"))
                item = AVPlayerItem(asset: asset)
            }
            // Surface real playback failures instead of a black screen:
            // previously nothing observed item.status, so a 403 / bad URL
            // left the player stuck on the spinner forever.
            itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
                Task { @MainActor in
                    guard let self, self.player.currentItem === item,
                          item.status == .failed else { return }
                    await self.handlePlaybackFailure(source: source, error: item.error)
                }
            }
            player.replaceCurrentItem(with: item)
            player.rate = Float(playbackSpeed)
            // A ready AVPlayerItem can still produce no video frame. Keep the
            // controls visible and retry instead of leaving a black player.
            Task {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard player.currentItem === item, !hasDisplayedVideoFrame,
                      errorMessage == nil else { return }
                await handlePlaybackFailure(source: source, error: nil)
            }
            // Resume prompt (mirrors PlayerActivity's resume dialog).
            if let progress = store.episodeProgress(slug: anime.slug, episode: currentEpisode.number),
               ShisenStore.shouldResume(progressMs: progress.progressMs, durationMs: progress.durationMs) {
                resumePositionMs = progress.progressMs
                showResumePrompt = true
            }
            player.play()
            isPlaying = true
            // Subtitles (Smart Merge pipeline).
            // Delay subtitle dari Pengaturan — sebelumnya tersimpan tapi
            // tidak pernah dipakai player.
            subtitleManager.offsetMs = settings.subtitleOffsetMs
            if settings.defaultSubtitleLang != AppSettings.subLangOff {
                await subtitleManager.loadFromTracks(source.subtitles, title: anime.displayTitle,
                                                     episode: currentEpisode.number)
            }
            scheduleHideControls()
        } catch {
            isPreparingPlayback = false
            isPlaying = false
            errorMessage = error.localizedDescription
        }
    }

    /// Dipanggil saat item gagal atau tidak menghasilkan frame video:
    /// coba server berikutnya yang belum dicoba, lalu coba pemutar native
    /// sebagai percobaan terakhir, baru tampilkan pesan error bila semua
    /// jalur sudah dicoba. Player tidak pernah diam di layar hitam.
    private func handlePlaybackFailure(source: StreamSource, error: Error?) async {
        isPlaying = false
        failedServers.insert(currentPreferredServer)
        let order: [StreamResolver.PreferredServer] = [.hianime, .hianimesSe, .anichan, .otakudesu]
        if let next = order.first(where: { !failedServers.contains($0) }) {
            errorMessage = "Server \(source.server) gagal, pindah ke server lain…"
            currentPreferredServer = next
            await loadCurrentEpisode(preferredServer: next, isAutoRetry: true)
        } else if !useNativePlayback {
            useNativePlayback = true
            failedServers = []
            currentPreferredServer = .hianime
            errorMessage = "Mencoba pemutar native…"
            await loadCurrentEpisode(preferredServer: .hianime, isAutoRetry: true)
        } else {
            isPreparingPlayback = false
            player.pause()
            errorMessage = error?.localizedDescription
                ?? "Gagal memutar video (server \(source.server))"
        }
    }

    func resumeFromSavedPosition() {
        showResumePrompt = false
        seek(to: Double(resumePositionMs) / 1000.0)
        player.play()
        isPlaying = true
    }

    func startFromBeginning() {
        showResumePrompt = false
        seek(to: 0)
        player.play()
        isPlaying = true
    }

    // MARK: - Playback controls

    func togglePlayPause() {
        if isPlaying { player.pause(); isPlaying = false } else { player.play(); isPlaying = true }
        saveProgress()
        scheduleHideControls()
    }

    func seek(to seconds: Double) {
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player.seek(to: time)
    }

    func seekBy(_ delta: Double) {
        seek(to: currentTime + delta)
        scheduleHideControls()
    }

    func setSpeed(_ speed: Double) {
        playbackSpeed = speed
        settings.playbackSpeed = speed
        player.rate = Float(speed)
        if !isPlaying { player.pause() }
    }

    func skipIntro() {
        guard let end = currentSource?.skipTimes?.intro?.endTime else { return }
        seek(to: end + 0.2)
    }

    func skipOutro() {
        guard let end = currentSource?.skipTimes?.outro?.endTime else { return }
        seek(to: end + 0.2)
    }

    func playNextEpisode() {
        guard hasNextEpisode else { return }
        currentIndex += 1
        autoSkippedInterval = nil
        Task { await loadCurrentEpisode() }
    }

    func playPreviousEpisode() {
        guard hasPreviousEpisode else { return }
        currentIndex -= 1
        autoSkippedInterval = nil
        Task { await loadCurrentEpisode() }
    }

    func switchServer(_ server: StreamResolver.PreferredServer) {
        Task { await loadCurrentEpisode(preferredServer: server) }
    }

    // MARK: - Picture in Picture

    func setupPiP(layer: AVPlayerLayer) {
        layerReadyObservation = layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.hasDisplayedVideoFrame = layer.isReadyForDisplay
                guard layer.isReadyForDisplay else { return }
                self.isPreparingPlayback = false
                self.errorMessage = nil
                self.scheduleHideControls()
            }
        }
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        pipController = AVPictureInPictureController(playerLayer: layer)
        pipAvailable = pipController != nil
    }

    func togglePiP() {
        if pipController?.isPictureInPictureActive == true {
            pipController?.stopPictureInPicture()
        } else {
            pipController?.startPictureInPicture()
        }
    }

    // MARK: - Progress / watched

    func saveProgress() {
        guard duration > 0 else { return }
        let progressMs = Int64(currentTime * 1000)
        let durationMs = Int64(duration * 1000)
        store.saveWatchProgress(slug: anime.slug, episode: currentEpisode.number,
                                progressMs: progressMs, durationMs: durationMs)
        store.saveHistory(anime: anime, episode: currentEpisode.number,
                          progressMs: progressMs, durationMs: durationMs)
        if Double(progressMs) / Double(durationMs) > 0.9 {
            store.markEpisodeWatched(slug: anime.slug, episode: currentEpisode.number)
        }
    }

    func pauseForBackground() {
        saveProgress()
        player.pause()
        isPlaying = false
    }

    // MARK: - Controls auto-hide

    func scheduleHideControls() {
        hideControlsTask?.cancel()
        showControls = true
        hideControlsTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            // Jangan sembunyikan kontrol bila video belum jalan / belum
            // siap / sedang error — kalau tidak, player terlihat hitam
            // tanpa tombol apapun dan user tidak bisa berbuat apa-apa.
            await MainActor.run {
                if hasDisplayedVideoFrame && isPlaying
                    && player.timeControlStatus == .playing
                    && duration > 0 && !isLoading
                    && !isPreparingPlayback && errorMessage == nil {
                    showControls = false
                }
            }
        }
    }

    func toggleControls() {
        if showControls {
            hideControlsTask?.cancel()
            showControls = false
        } else {
            scheduleHideControls()
        }
    }

    // MARK: - Time observer tick

    private func tick(time: CMTime) {
        let seconds = time.seconds
        guard seconds.isFinite else { return }
        currentTime = seconds
        if let item = player.currentItem, item.duration.seconds.isFinite {
            duration = item.duration.seconds
        }
        // Subtitle overlay.
        subtitleText = subtitleManager.currentText(at: Int64(seconds * 1000))
        // AniSkip needs the real duration, which is only known once the
        // AVPlayerItem loads — fetch once, lazily, from the time observer.
        if !aniSkipFetched, duration > 60, currentSource?.skipTimes == nil {
            aniSkipFetched = true
            let malId = anime.idMal > 0 ? anime.idMal : store.malId(for: anime.slug)
            Task {
                let skips = await AniSkipClient.getSkipTimes(
                    malId: malId, episodeNumber: currentEpisode.number,
                    durationSeconds: duration)
                if skips.intro != nil || skips.outro != nil {
                    currentSource?.skipTimes = skips
                }
            }
        }
        // Skip OP/ED buttons + auto-skip.
        if let skips = currentSource?.skipTimes {
            let inIntro = skips.intro.map { seconds >= $0.startTime && seconds < $0.endTime } ?? false
            let inOutro = skips.outro.map { seconds >= $0.startTime && seconds < $0.endTime } ?? false
            showSkipIntro = inIntro
            showSkipOutro = inOutro
            if settings.autoSkipEnabled {
                if inIntro, autoSkippedInterval != "op" {
                    autoSkippedInterval = "op"
                    seek(to: (skips.intro?.endTime ?? seconds) + 0.2)
                } else if inOutro, autoSkippedInterval != "ed" {
                    autoSkippedInterval = "ed"
                    seek(to: (skips.outro?.endTime ?? seconds) + 0.2)
                }
            }
        } else {
            showSkipIntro = false
            showSkipOutro = false
        }
        // Periodic progress save (every 5s).
        if seconds - lastSaveTime >= 5 {
            lastSaveTime = seconds
            saveProgress()
        }
    }
}

// MARK: - AVPlayerLayer container

final class PlayerLayerUIView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    var onLayerReady: ((AVPlayerLayer) -> Void)?

    func makeUIView(context: Context) -> PlayerLayerUIView {
        let view = PlayerLayerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        view.backgroundColor = .black
        onLayerReady?(view.playerLayer)
        return view
    }

    func updateUIView(_ uiView: PlayerLayerUIView, context: Context) {
        uiView.playerLayer.player = player
    }
}

// MARK: - View

struct PlayerView: View {
    var anime: Anime
    var episodes: [Episode]
    var startIndex: Int

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var viewModel: PlayerViewModel

    init(anime: Anime, episodes: [Episode], startIndex: Int) {
        self.anime = anime
        self.episodes = episodes
        self.startIndex = startIndex
        _viewModel = StateObject(wrappedValue: PlayerViewModel(anime: anime, episodes: episodes,
                                                               startIndex: startIndex))
    }

    private let speeds: [Double] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PlayerLayerView(player: viewModel.player) { layer in
                viewModel.setupPiP(layer: layer)
            }
            .ignoresSafeArea()

            // Area tap transparan di atas video (di bawah kontrol):
            // tap di mana saja memunculkan/menyembunyikan kontrol.
            // Sebelumnya tap hanya menempel di layer video dan tidak
            // selalu sampai, jadi kontrol bisa hilang tanpa bisa kembali.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { viewModel.toggleControls() }

            if viewModel.isLoading || viewModel.isPreparingPlayback {
                VStack(spacing: 12) {
                    ProgressView().tint(.white).scaleEffect(1.4)
                    Text(viewModel.currentServerName.isEmpty
                         ? "Mencari stream Episode \(viewModel.currentEpisode.number)…"
                         : "Memuat dari \(viewModel.currentServerName)…")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.8))
                }
            }

            // Subtitle overlay (always visible, above the video).
            if !viewModel.subtitleText.isEmpty {
                VStack {
                    Spacer()
                    Text(viewModel.subtitleText)
                        .font(.system(size: CGFloat(settings.subtitleFontSize), weight: .semibold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(settings.subtitleBackgroundEnabled ? .black.opacity(0.65) : .clear)
                        .cornerRadius(6)
                        .padding(.horizontal, 24)
                        .padding(.bottom, viewModel.showControls ? 132 : 48)
                }
            }

            // Skip OP / ED buttons.
            if viewModel.showSkipIntro || viewModel.showSkipOutro {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        if viewModel.showSkipIntro {
                            Button("Lewati OP") { viewModel.skipIntro() }
                                .buttonStyle(.borderedProminent)
                                .tint(themeManager.current.accent)
                        } else if viewModel.showSkipOutro {
                            Button("Lewati ED") { viewModel.skipOutro() }
                                .buttonStyle(.borderedProminent)
                                .tint(themeManager.current.accent)
                        }
                    }
                    .padding(.trailing, 20)
                    .padding(.bottom, viewModel.showControls ? 140 : 100)
                }
            }

            // Controls overlay.
            if viewModel.showControls {
                VStack {
                    topBar
                    Spacer()
                    centerControls
                    Spacer()
                    bottomBar
                }
            }

            if let errorMessage = viewModel.errorMessage {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.orange)
                    Text(errorMessage)
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                    Button("Coba Lagi") {
                        Task { await viewModel.loadCurrentEpisode() }
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Tutup") { dismiss() }
                        .foregroundStyle(.white)
                }
                .padding(24)
                .background(.black.opacity(0.8))
                .cornerRadius(16)
                .padding(.horizontal, 32)
            }
        }
        .alert("Lanjutkan menonton?", isPresented: $viewModel.showResumePrompt) {
            Button("Lanjutkan dari \(formatTime(Double(viewModel.resumePositionMs) / 1000))") {
                viewModel.resumeFromSavedPosition()
            }
            Button("Mulai dari awal", role: .cancel) { viewModel.startFromBeginning() }
        } message: {
            Text("Episode \(viewModel.currentEpisode.number) sudah pernah ditonton sebagian.")
        }
        .task { await viewModel.loadCurrentEpisode() }
        .onDisappear { viewModel.pauseForBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .statusBar(hidden: !viewModel.showControls)
    }

    // MARK: - Controls

    private var topBar: some View {
        HStack {
            Button { viewModel.pauseForBackground(); dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(.black.opacity(0.5))
                    .clipShape(Circle())
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(anime.displayTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .foregroundStyle(.white)
                Text("Episode \(viewModel.currentEpisode.number)" +
                     (viewModel.currentServerName.isEmpty ? "" : " • \(viewModel.currentServerName)"))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.8))
            }
            Spacer()
            Menu {
                Button("HiAnime") { viewModel.switchServer(.hianime) }
                Button("HiAnimes.se") { viewModel.switchServer(.hianimesSe) }
                Button("AniChan") { viewModel.switchServer(.anichan) }
                Button("Otakudesu") { viewModel.switchServer(.otakudesu) }
            } label: {
                Text("Server")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.5))
                    .cornerRadius(14)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var centerControls: some View {
        HStack(spacing: 48) {
            Button { viewModel.seekBy(-10) } label: {
                Image(systemName: "gobackward.10")
                    .font(.system(size: 28))
                    .foregroundStyle(.white)
            }
            Button { viewModel.togglePlayPause() } label: {
                Image(systemName: viewModel.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.white)
            }
            Button { viewModel.seekBy(10) } label: {
                Image(systemName: "goforward.10")
                    .font(.system(size: 28))
                    .foregroundStyle(.white)
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text(formatTime(viewModel.currentTime))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
                Slider(value: Binding(
                    get: { viewModel.currentTime },
                    set: { viewModel.seek(to: $0) }),
                       in: 0...(viewModel.duration > 0 ? viewModel.duration : 1))
                    .tint(themeManager.current.accent)
                Text(formatTime(viewModel.duration))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
            }
            HStack(spacing: 20) {
                Button { viewModel.playPreviousEpisode() } label: {
                    Image(systemName: "backward.end.fill")
                }
                .disabled(!viewModel.hasPreviousEpisode)
                Menu {
                    ForEach(speeds, id: \.self) { speed in
                        Button("\(speed, specifier: "%.2g")×") { viewModel.setSpeed(speed) }
                    }
                } label: {
                    Text("\(viewModel.playbackSpeed, specifier: "%.2g")×")
                        .font(.system(size: 13, weight: .bold))
                }
                Button { viewModel.playNextEpisode() } label: {
                    Image(systemName: "forward.end.fill")
                }
                .disabled(!viewModel.hasNextEpisode)
                Spacer()
                if viewModel.pipAvailable {
                    Button { viewModel.togglePiP() } label: {
                        Image(systemName: "pip.enter")
                    }
                }
            }
            .font(.system(size: 18))
            .foregroundStyle(.white)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .background(
            LinearGradient(colors: [.clear, .black.opacity(0.7)],
                           startPoint: .top, endPoint: .bottom)
        )
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }
}
