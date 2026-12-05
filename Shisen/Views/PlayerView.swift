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
import UIKit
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
    enum SubtitleChoice: String, CaseIterable {
        case automatic
        case english
        case gemini
        case off

        var title: String {
            switch self {
            case .automatic: "Indonesia (Otomatis)"
            case .english: "English"
            case .gemini: "Gemini AI"
            case .off: "Mati"
            }
        }

        var shortTitle: String {
            switch self {
            case .automatic: "ID"
            case .english: "EN"
            case .gemini: "AI"
            case .off: "CC"
            }
        }
    }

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
    @Published var videoSize: CGSize = .zero
    @Published var subtitleChoice: SubtitleChoice = .automatic
    @Published var subtitleText = ""
    @Published var subtitleTranslationError: String?
    @Published var isLoadingSubtitle = false
    @Published var showSkipIntro = false
    @Published var showSkipOutro = false
    @Published var isLoading = false
    @Published var isPreparingPlayback = false
    @Published var errorMessage: String?
    @Published var playbackSpeed: Double = 1.0
    @Published var showResumePrompt = false
    @Published var resumePositionMs: Int64 = 0
    @Published var currentServerName = ""

    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var hlsLoader: HLSResourceLoaderDelegate?
    private var itemStatusObservation: NSKeyValueObservation?
    private var itemSizeObservation: NSKeyValueObservation?
    private var playbackStatusObservation: NSKeyValueObservation?
    private var lastSaveTime: Double = 0
    private var autoSkippedInterval: String?
    private var aniSkipFetched = false
    private var currentSource: StreamSource?
    // Server yang sudah dicoba & gagal memutar di episode ini — dipakai
    // untuk pindah server otomatis saat item AVPlayer gagal (mis. CDN
    // diblokir di jaringan user), bukan diam di layar hitam.
    private var failedServers: Set<StreamResolver.PreferredServer> = []
    private var currentPreferredServer: StreamResolver.PreferredServer = .hianime
    // Prefer native AVPlayer HLS; use the custom loader only when a server
    // rejects AVPlayer's native request headers.
    private var useHLSResourceLoader = false

    init(anime: Anime, episodes: [Episode], startIndex: Int) {
        self.anime = anime
        self.episodes = episodes
        self.currentIndex = startIndex
        self.playbackSpeed = settings.playbackSpeed
        if settings.defaultSubtitleLang == AppSettings.subLangOff {
            self.subtitleChoice = .off
        } else if settings.defaultSubtitleLang == AppSettings.subLangEN {
            self.subtitleChoice = .english
        } else if settings.geminiTranslationEnabled {
            self.subtitleChoice = .gemini
        }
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
        playbackStatusObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) {
            [weak self] player, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let isPlaying = player.timeControlStatus == .playing
                self.isPlaying = isPlaying
                if isPlaying && !self.isLoading { self.isPreparingPlayback = false }
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.playNextEpisode() }
            }
    }

    deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    var currentEpisode: Episode { episodes[currentIndex] }
    var hasNextEpisode: Bool { currentIndex + 1 < episodes.count }
    var hasPreviousEpisode: Bool { currentIndex > 0 }

    func selectSubtitle(_ choice: SubtitleChoice) async {
        subtitleChoice = choice
        switch choice {
        case .automatic:
            subtitleManager.setEnabled(true)
            settings.defaultSubtitleLang = AppSettings.subLangID
            settings.geminiTranslationEnabled = false
        case .english:
            subtitleManager.setEnabled(true)
            settings.defaultSubtitleLang = AppSettings.subLangEN
            settings.geminiTranslationEnabled = false
        case .gemini:
            subtitleManager.setEnabled(true)
            settings.defaultSubtitleLang = AppSettings.subLangID
            settings.geminiTranslationEnabled = true
        case .off:
            settings.defaultSubtitleLang = AppSettings.subLangOff
            subtitleManager.setEnabled(false)
            subtitleManager.clearCues()
            subtitleText = ""
            subtitleTranslationError = nil
            isLoadingSubtitle = false
            return
        }

        guard let source = currentSource else {
            subtitleTranslationError = "Stream belum siap untuk memuat subtitle."
            return
        }
        await loadSubtitles(
            from: source,
            preferGemini: choice == .gemini,
            preferEnglish: choice == .english)
    }

    private func loadSubtitles(from source: StreamSource,
                               preferGemini: Bool,
                               preferEnglish: Bool = false) async {
        isLoadingSubtitle = true
        defer { isLoadingSubtitle = false }
        subtitleManager.offsetMs = settings.subtitleOffsetMs
        subtitleManager.clearCues()
        subtitleTranslationError = nil
        await subtitleManager.loadFromTracks(
            source.subtitles,
            title: anime.displayTitle,
            episode: currentEpisode.number,
            preferGemini: preferGemini,
            preferEnglish: preferEnglish)
        subtitleTranslationError = subtitleManager.translationError
        subtitleText = subtitleManager.currentText(at: Int64(currentTime * 1000))
    }

    // MARK: - Loading

    func loadCurrentEpisode(preferredServer: StreamResolver.PreferredServer = .hianime,
                            isAutoRetry: Bool = false) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        if !isAutoRetry {
            failedServers = []
            currentPreferredServer = preferredServer
            useHLSResourceLoader = false
        }
        currentServerName = ""
        isPreparingPlayback = true
        isLoadingSubtitle = false
        saveProgress()
        subtitleManager.clearCues()
        subtitleTranslationError = nil
        subtitleText = ""
        videoSize = .zero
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
            if !source.isHls || !useHLSResourceLoader {
                // Use AVPlayer's native HLS path first; progressive media is
                // always native. The custom loader is a server compatibility fallback.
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
                    guard let self, self.player.currentItem === item else { return }
                    if item.status == .readyToPlay {
                        self.isPreparingPlayback = false
                    } else if item.status == .failed {
                        await self.handlePlaybackFailure(source: source, error: item.error)
                    }
                }
            }
            player.replaceCurrentItem(with: item)
            isLoading = false
            itemSizeObservation = item.observe(\.presentationSize, options: [.initial, .new]) {
                [weak self] item, _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.player.currentItem === item else { return }
                        self.videoSize = item.presentationSize
                    }
                }
            player.rate = Float(playbackSpeed)
            // Retry sources that never become ready or start playback.
            Task {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard player.currentItem === item,
                      item.status != .failed,
                      item.status == .unknown || player.currentTime().seconds < 0.5,
                      errorMessage == nil else { return }
                await handlePlaybackFailure(source: source, error: nil)
            }
            // Resume prompt (mirrors PlayerActivity's resume dialog).
            if let progress = store.episodeProgress(slug: anime.storageKey, episode: currentEpisode.number),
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
                subtitleManager.setEnabled(true)
                await loadSubtitles(
                    from: source,
                    preferGemini: subtitleChoice == .gemini,
                    preferEnglish: subtitleChoice == .english)
            } else {
                subtitleManager.setEnabled(false)
            }
        } catch {
            isPreparingPlayback = false
            isPlaying = false
            // Pembatalan tugas (mis. player ditutup saat stream masih
            // dimuat) bukan error: jangan tampilkan "cancelled".
            // URLSession bisa melempar CancellationError ATAU
            // URLError(.cancelled) saat tugas dibatalkan — abaikan keduanya.
            if error is CancellationError
                || (error as? URLError)?.code == .cancelled { return }
            errorMessage = error.localizedDescription
        }
    }

    /// Retry HLS with the compatibility loader, then try another server.
    private func handlePlaybackFailure(source: StreamSource, error: Error?) async {
        isPlaying = false
        if source.isHls && !useHLSResourceLoader {
            useHLSResourceLoader = true
            errorMessage = "Mencoba koneksi stream alternatif…"
            await loadCurrentEpisode(preferredServer: currentPreferredServer, isAutoRetry: true)
            return
        }
        failedServers.insert(currentPreferredServer)
        let order: [StreamResolver.PreferredServer] = [.hianime, .hianimesSe, .anichan, .otakudesu]
        if let next = order.first(where: { !failedServers.contains($0) }) {
            errorMessage = "Server \(source.server) gagal, pindah ke server lain…"
            useHLSResourceLoader = false
            currentPreferredServer = next
            await loadCurrentEpisode(preferredServer: next, isAutoRetry: true)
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
    }

    func seek(to seconds: Double) {
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player.seek(to: time)
    }

    func seekBy(_ delta: Double) {
        seek(to: currentTime + delta)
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

    func switchEpisode(to index: Int) {
        guard episodes.indices.contains(index), index != currentIndex else { return }
        currentIndex = index
        autoSkippedInterval = nil
        Task { await loadCurrentEpisode() }
    }

    func switchServer(_ server: StreamResolver.PreferredServer) {
        Task { await loadCurrentEpisode(preferredServer: server) }
    }

    // MARK: - Progress / watched

    func saveProgress() {
        guard duration > 0 else { return }
        let progressMs = Int64(currentTime * 1000)
        let durationMs = Int64(duration * 1000)
        store.saveWatchProgress(slug: anime.storageKey, episode: currentEpisode.number,
                                progressMs: progressMs, durationMs: durationMs)
        store.saveHistory(anime: anime, episode: currentEpisode.number,
                          progressMs: progressMs, durationMs: durationMs)
        if Double(progressMs) / Double(durationMs) > 0.9 {
            store.markEpisodeWatched(slug: anime.storageKey, episode: currentEpisode.number)
        }
    }

    func pauseForBackground() {
        saveProgress()
        player.pause()
        isPlaying = false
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
            let malId = anime.idMal > 0 ? anime.idMal : store.malId(for: anime.storageKey)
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

// MARK: - Native iOS player

private enum VideoScalingMode: String, CaseIterable {
    case fit
    case fill
    case stretch

    var title: String {
        switch self {
        case .fit: "Fit — seluruh gambar"
        case .fill: "Isi layar — potong sisi"
        case .stretch: "Regang — penuh, rasio berubah"
        }
    }

    var shortTitle: String {
        switch self {
        case .fit: "Fit"
        case .fill: "Fill"
        case .stretch: "Stretch"
        }
    }

    var videoGravity: AVLayerVideoGravity {
        switch self {
        case .fit: .resizeAspect
        case .fill: .resizeAspectFill
        case .stretch: .resize
        }
    }
}

private enum PlayerGestureControl {
    case brightness
    case volume

    var title: String {
        switch self {
        case .brightness: "Kecerahan"
        case .volume: "Volume"
        }
    }

    var symbol: String {
        switch self {
        case .brightness: "sun.max.fill"
        case .volume: "speaker.wave.2.fill"
        }
    }
}

@MainActor
private final class PlayerPictureInPictureManager: NSObject, ObservableObject, AVPictureInPictureControllerDelegate {
    @Published private(set) var isSupported = AVPictureInPictureController.isPictureInPictureSupported()
    @Published private(set) var isPossible = false
    @Published private(set) var isActive = false

    private var controller: AVPictureInPictureController?
    private var possibleObservation: NSKeyValueObservation?
    private weak var attachedPlayerLayer: AVPlayerLayer?

    func attach(to playerLayer: AVPlayerLayer) {
        guard isSupported, attachedPlayerLayer !== playerLayer, !isActive else { return }
        possibleObservation = nil
        attachedPlayerLayer = playerLayer
        guard let controller = AVPictureInPictureController(playerLayer: playerLayer) else {
            isSupported = false
            return
        }
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        self.controller = controller
        possibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) {
            [weak self] controller, _ in
            let isPossible = controller.isPictureInPicturePossible
            Task { @MainActor in
                self?.isPossible = isPossible
            }
        }
    }

    func start() {
        guard isPossible else { return }
        controller?.startPictureInPicture()
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor [weak self] in self?.isActive = true }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isActive = false
            self.isPossible = self.controller?.isPictureInPicturePossible ?? false
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isActive = false
            self.isPossible = self.controller?.isPictureInPicturePossible ?? false
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(true)
    }
}

private final class PlayerLayerView: UIView {
    let playerLayer = AVPlayerLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.addSublayer(playerLayer)
        backgroundColor = .black
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        layer.addSublayer(playerLayer)
        backgroundColor = .black
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        playerLayer.frame = bounds
    }
}

private struct NativePlayerSurfaceView: UIViewRepresentable {
    let player: AVPlayer
    let scalingMode: VideoScalingMode
    let pictureInPictureController: PlayerPictureInPictureManager

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = scalingMode.videoGravity
        pictureInPictureController.attach(to: view.playerLayer)
        return view
    }

    func updateUIView(_ view: PlayerLayerView, context: Context) {
        if view.playerLayer.player !== player {
            view.playerLayer.player = player
        }
        view.playerLayer.videoGravity = scalingMode.videoGravity
        pictureInPictureController.attach(to: view.playerLayer)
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
    @StateObject private var pictureInPictureController = PlayerPictureInPictureManager()
    @AppStorage("player_video_scaling_mode") private var videoScalingModeRaw = VideoScalingMode.fill.rawValue
    @AppStorage("player_video_scaling_mode_migrated") private var didMigrateVideoScalingMode = false
    @State private var controlsVisible = true
    @State private var isVideoLocked = false
    @State private var isScrubbing = false
    @State private var scrubberValue = 0.0
    @State private var activeGestureControl: PlayerGestureControl?
    @State private var isAdjustingVideo = false
    @State private var gestureStartValue: CGFloat = 0
    @State private var gestureValue: CGFloat = 0
    @State private var hideControlsTask: Task<Void, Never>?
    @State private var gestureHUDTask: Task<Void, Never>?
    @State private var macVolume: Float = 1.0
    @State private var showMacScalingPopover = false
    @State private var showMacSpeedPopover = false
    @State private var showMacSubtitlePopover = false
    @State private var showMacSourcePopover = false
    @State private var showMacEpisodePopover = false

    init(anime: Anime, episodes: [Episode], startIndex: Int) {
        self.anime = anime
        self.episodes = episodes
        self.startIndex = startIndex
        _viewModel = StateObject(wrappedValue: PlayerViewModel(anime: anime, episodes: episodes,
                                                               startIndex: startIndex))
    }

    /// Judul episode yang sedang diputar (sudah diterjemahkan ke Bahasa
    /// Indonesia oleh DetailView sebelum player dibuka). Kosong bila episode
    /// belum punya judul — pemanggil menampilkan "Episode N" saja.
    private var currentEpisodeTitle: String {
        viewModel.currentEpisode.title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Layar loading ala Nuvio: banner anime + judul sebagai latar saat
    /// stream dicari/dimuat, supaya tidak menampilkan frame/poster lama di
    /// layar hitam. Hilang sendiri begitu video mulai diputar.
    private var loadingBackdrop: some View {
        ZStack {
            Color.clear
                .overlay {
                    AsyncImage(url: URL(string: anime.banner.isEmpty ? anime.poster : anime.banner)) { phase in
                        switch phase {
                        case .success(let image): image.resizable().scaledToFill()
                        default: Color(red: 0.07, green: 0.07, blue: 0.11)
                        }
                    }
                }
                .clipped()
            LinearGradient(colors: [.black.opacity(0.35), .black.opacity(0.84)],
                           startPoint: .top, endPoint: .bottom)
            VStack(spacing: 10) {
                Spacer()
                #if targetEnvironment(macCatalyst)
                let titleSize: CGFloat = 32
                let epTitleSize: CGFloat = 20
                let epNumSize: CGFloat = 16
                #else
                let titleSize: CGFloat = 24
                let epTitleSize: CGFloat = 17
                let epNumSize: CGFloat = 14
                #endif
                Text(anime.displayTitle)
                    .font(.system(size: titleSize, weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 24)
                if !currentEpisodeTitle.isEmpty {
                    Text(currentEpisodeTitle)
                        .font(.system(size: epTitleSize, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, 24)
                }
                if currentEpisodeTitle.isEmpty
                    || currentEpisodeTitle.localizedCaseInsensitiveCompare(
                        "Episode \(viewModel.currentEpisode.number)") != .orderedSame {
                    Text("Episode \(viewModel.currentEpisode.number)")
                        .font(.system(size: epNumSize, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                }
                ProgressView().tint(.white).scaleEffect(1.2)
                Text(viewModel.currentServerName.isEmpty
                     ? "Mencari stream Episode \(viewModel.currentEpisode.number)…"
                     : "Memuat dari \(viewModel.currentServerName)…")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.8))
                Spacer()
            }
            .padding(.vertical, 20)

            // Tombol tutup saja saat loading agar judul & episode di tengah tidak bertumpuk kontrol
            #if targetEnvironment(macCatalyst)
            VStack {
                HStack {
                    Spacer()
                    Button { closePlayer() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(.black.opacity(0.55), in: Circle())
                            .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.escape, modifiers: [])
                }
                .padding(.top, 26)
                .padding(.trailing, 36)
                Spacer()
            }
            #else
            VStack {
                HStack {
                    Button { closePlayer() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(.black.opacity(0.52), in: Circle())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
                .padding(.top, 16)
                .padding(.leading, 20)
                Spacer()
            }
            #endif
        }
        .clipped()
    }

    private let speeds: [Double] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
    private var videoScalingMode: VideoScalingMode {
        VideoScalingMode(rawValue: videoScalingModeRaw) ?? .fit
    }

    var body: some View {
        GeometryReader { geometry in
            let stageSize = videoStageSize(in: geometry.size)
            let stageOrigin = CGPoint(x: (geometry.size.width - stageSize.width) / 2,
                                      y: (geometry.size.height - stageSize.height) / 2)

            ZStack {
                Color.black.ignoresSafeArea()
                NativePlayerSurfaceView(
                    player: viewModel.player,
                    scalingMode: videoScalingMode,
                    pictureInPictureController: pictureInPictureController)
                    .frame(width: stageSize.width, height: stageSize.height)
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if !isVideoLocked { toggleControls() }
                    }
                    .highPriorityGesture(
                        DragGesture(minimumDistance: 12)
                            .onChanged { value in
                                adjustPlayback(value, in: geometry.size)
                            }
                            .onEnded { _ in
                                finishPlaybackAdjustment()
                            })

                if viewModel.isLoading || viewModel.isPreparingPlayback {
                    loadingBackdrop
                        .frame(width: stageSize.width, height: stageSize.height)
                }

                if controlsVisible && !isVideoLocked && !viewModel.isLoading && !viewModel.isPreparingPlayback {
                    controlsOverlay
                        .frame(width: stageSize.width, height: stageSize.height)
                        .transition(.opacity)
                }

                if isVideoLocked {
                    Button(action: unlockVideoControls) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .background(.black.opacity(0.65), in: Circle())
                            .overlay(Circle().stroke(.white.opacity(0.2), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Buka kunci kontrol video")
                    .position(x: stageOrigin.x + 68,
                              y: stageOrigin.y + stageSize.height / 2)
                    .transition(.opacity)
                }

                if viewModel.isLoadingSubtitle && viewModel.subtitleText.isEmpty {
                    Label(
                        viewModel.subtitleChoice == .gemini
                            ? "Menerjemahkan dengan Gemini…"
                            : viewModel.subtitleChoice == .english
                                ? "Memuat subtitle English…"
                            : "Mencari subtitle Indonesia…",
                        systemImage: "captions.bubble")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(.black.opacity(0.7), in: Capsule())
                        .position(x: geometry.size.width / 2,
                                  y: stageOrigin.y + stageSize.height * 0.78)
                        .allowsHitTesting(false)
                }

                if !viewModel.subtitleText.isEmpty {
                    #if targetEnvironment(macCatalyst)
                    let subSize = CGFloat(settings.subtitleFontSize) * 1.35
                    let subPositionRatio = (controlsVisible && !isVideoLocked)
                        ? min(settings.subtitleVerticalPosition, 0.81)
                        : min(settings.subtitleVerticalPosition + 0.03, 0.93)
                    #else
                    let subSize = CGFloat(settings.subtitleFontSize)
                    let subPositionRatio = settings.subtitleVerticalPosition
                    #endif
                    Text(viewModel.subtitleText)
                        .font(.system(size: subSize, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(settings.subtitleBackgroundEnabled ? .black.opacity(0.65) : .clear)
                        .cornerRadius(6)
                        .frame(maxWidth: max(0, stageSize.width - 48))
                        .position(x: stageOrigin.x + stageSize.width / 2,
                                  y: stageOrigin.y + stageSize.height * subPositionRatio)
                        .allowsHitTesting(false)
                }

                if let message = viewModel.subtitleTranslationError {
                    VStack {
                        Text(message)
                            .font(.footnote)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white)
                            .padding(10)
                            .background(.black.opacity(0.75))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        Spacer()
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 56)
                    .allowsHitTesting(false)
                }

                if viewModel.showSkipIntro || viewModel.showSkipOutro {
                    Group {
                        if viewModel.showSkipIntro {
                            Button("Lewati OP") { viewModel.skipIntro() }
                        } else {
                            Button("Lewati ED") { viewModel.skipOutro() }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(themeManager.current.accent)
                    .position(x: stageOrigin.x + stageSize.width - 76,
                              y: stageOrigin.y + stageSize.height * 0.56)
                    .opacity(controlsVisible && !isVideoLocked ? 1 : 0)
                    .allowsHitTesting(controlsVisible && !isVideoLocked)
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
                        Button("Tutup") { closePlayer() }
                            .foregroundStyle(.white)
                    }
                    .padding(24)
                    .background(.black.opacity(0.8))
                    .cornerRadius(16)
                    .padding(.horizontal, 32)
                }

                if let activeGestureControl {
                    VStack(spacing: 8) {
                        Image(systemName: activeGestureControl.symbol)
                            .font(.system(size: 20, weight: .semibold))
                        Text(activeGestureControl.title)
                            .font(.system(size: 11, weight: .medium))
                        Text("\(Int((gestureValue * 100).rounded()))%")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                        ProgressView(value: Double(gestureValue))
                            .tint(.white)
                            .frame(width: 42)
                    }
                    .foregroundStyle(.white)
                    .padding(12)
                    .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 16))
                    .position(x: geometry.size.width * (activeGestureControl == .brightness ? 0.14 : 0.86),
                              y: geometry.size.height / 2)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
        }
        .ignoresSafeArea()
        .background(.black)
        .alert("Lanjutkan menonton?", isPresented: $viewModel.showResumePrompt) {
            Button("Lanjutkan dari \(formatTime(Double(viewModel.resumePositionMs) / 1000))") {
                viewModel.resumeFromSavedPosition()
            }
            Button("Mulai dari awal", role: .cancel) { viewModel.startFromBeginning() }
        } message: {
            Text("Episode \(viewModel.currentEpisode.number) sudah pernah ditonton sebagian.")
        }
        .task { await viewModel.loadCurrentEpisode() }
        .onChange(of: viewModel.isPlaying) { _, isPlaying in
            if isPlaying {
                #if targetEnvironment(macCatalyst)
                revealControlsAndScheduleHide()
                #else
                hideControlsTask?.cancel()
                withAnimation(.easeInOut(duration: 0.2)) {
                    controlsVisible = false
                }
                #endif
            } else {
                hideControlsTask?.cancel()
                #if targetEnvironment(macCatalyst)
                controlsVisible = true
                #endif
            }
        }
        .onDisappear {
            hideControlsTask?.cancel()
            gestureHUDTask?.cancel()
            #if !targetEnvironment(macCatalyst)
            InterfaceOrientationManager.set(.portrait)
            #endif
        }
        .onAppear {
            migrateVideoScalingMode()
            #if !targetEnvironment(macCatalyst)
            InterfaceOrientationManager.set(.landscape)
            #endif
        }
        .interactiveDismissDisabled()
        .toolbar(.hidden, for: .navigationBar)
        .statusBar(hidden: true)
    }

    // MARK: - Controls

    private var controlsOverlay: some View {
        #if targetEnvironment(macCatalyst)
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.75), location: 0),
                    .init(color: .clear, location: 0.28),
                    .init(color: .clear, location: 0.62),
                    .init(color: .black.opacity(0.86), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom)
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                macTopBar
                Spacer(minLength: 0)
                macCenterControls
                Spacer(minLength: 0)
                macBottomDock
            }
            .padding(.horizontal, 36)
            .padding(.top, 26)
            .padding(.bottom, 26)
        }
        #else
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.68), location: 0),
                    .init(color: .clear, location: 0.38),
                    .init(color: .clear, location: 0.58),
                    .init(color: .black.opacity(0.72), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom)
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                playbackControls
                Spacer(minLength: 0)
                timelineControls
            }
            .padding(.horizontal, 44)
            .padding(.vertical, 10)
        }
        #endif
    }

    #if targetEnvironment(macCatalyst)
    private var macTopBar: some View {
        HStack(spacing: 12) {
            Spacer()

            if pictureInPictureController.isSupported {
                Button {
                    pictureInPictureController.start()
                } label: {
                    Image(systemName: "pip.enter")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(pictureInPictureController.isPossible ? 1 : 0.45))
                        .frame(width: 42, height: 42)
                        .background(.black.opacity(0.55), in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(!pictureInPictureController.isPossible)
                .accessibilityLabel("Mulai Picture in Picture")
            }

            Button(action: lockVideoControls) {
                Image(systemName: "lock.open.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(.black.opacity(0.55), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Kunci kontrol video")

            Button {
                toggleMacFullscreen()
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(.black.opacity(0.55), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .keyboardShortcut("f", modifiers: [])
            .accessibilityLabel("Layar penuh")

            Button { closePlayer() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(.black.opacity(0.55), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.escape, modifiers: [])
            .accessibilityLabel("Tutup player")
        }
    }

    private var macCenterControls: some View {
        HStack(spacing: 48) {
            Button { viewModel.seekBy(-10) } label: {
                Image(systemName: "gobackward.10")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 58, height: 58)
                    .background(.black.opacity(0.45), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.leftArrow, modifiers: [])
            .accessibilityLabel("Mundur 10 detik")

            Button { viewModel.togglePlayPause() } label: {
                Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 72, height: 72)
                    .background(.white, in: Circle())
                    .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.space, modifiers: [])
            .accessibilityLabel(viewModel.isPlaying ? "Jeda" : "Putar")

            Button { viewModel.seekBy(10) } label: {
                Image(systemName: "goforward.10")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 58, height: 58)
                    .background(.black.opacity(0.45), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.rightArrow, modifiers: [])
            .accessibilityLabel("Maju 10 detik")
        }
    }

    private var macBottomDock: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Judul & episode di kiri bawah tepat di atas progress bar (ala Nuvio)
            VStack(alignment: .leading, spacing: 3) {
                Text(anime.displayTitle)
                    .font(.system(size: 22, weight: .bold))
                    .lineLimit(1)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 6, y: 2)
                let epSub = currentEpisodeTitle.isEmpty
                    ? "Episode \(viewModel.currentEpisode.number)"
                    : "Episode \(viewModel.currentEpisode.number) • \(currentEpisodeTitle)"
                Text(epSub + (viewModel.currentServerName.isEmpty ? "" : " • \(viewModel.currentServerName)"))
                    .font(.system(size: 14, weight: .medium))
                    .lineLimit(1)
                    .foregroundStyle(.white.opacity(0.85))
            }

            // Progress bar penuh tanpa kotak pembungkus
            Slider(
                value: Binding(
                    get: { isScrubbing ? scrubberValue : viewModel.currentTime },
                    set: { scrubberValue = $0 }),
                in: 0...max(viewModel.duration, 1),
                onEditingChanged: { editing in
                    if editing {
                        scrubberValue = viewModel.currentTime
                        isScrubbing = true
                    } else {
                        viewModel.seek(to: scrubberValue)
                        isScrubbing = false
                    }
                })
                .tint(.white)
                .disabled(viewModel.duration <= 0)

            // Bar kontrol bawah: kiri (menu pengaturan player), kanan (volume + waktu)
            HStack(spacing: 12) {
                macActionCircleButton(icon: "aspectratio", label: "Ukuran video") {
                    showMacScalingPopover = true
                }
                .popover(isPresented: $showMacScalingPopover) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Ukuran Video")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.top, 6)
                        ForEach(VideoScalingMode.allCases, id: \.self) { mode in
                            Button {
                                videoScalingModeRaw = mode.rawValue
                                showMacScalingPopover = false
                            } label: {
                                HStack {
                                    Text(mode.title)
                                    Spacer()
                                    if videoScalingMode == mode {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(themeManager.current.accent)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(8)
                    .frame(minWidth: 180)
                }

                macActionCircleButton(icon: "gauge.with.dots.needle.67percent", label: "Kecepatan") {
                    showMacSpeedPopover = true
                }
                .popover(isPresented: $showMacSpeedPopover) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Kecepatan Putar")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.top, 6)
                        ForEach(speeds, id: \.self) { speed in
                            Button {
                                viewModel.setSpeed(speed)
                                showMacSpeedPopover = false
                            } label: {
                                HStack {
                                    Text(String(format: "%.2g×", speed))
                                    Spacer()
                                    if viewModel.playbackSpeed == speed {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(themeManager.current.accent)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(8)
                    .frame(minWidth: 160)
                }

                macActionCircleButton(icon: "captions.bubble", label: "Subtitle") {
                    showMacSubtitlePopover = true
                }
                .popover(isPresented: $showMacSubtitlePopover) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Subtitle")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.top, 6)
                        ForEach(PlayerViewModel.SubtitleChoice.allCases, id: \.self) { choice in
                            Button {
                                showMacSubtitlePopover = false
                                Task { await viewModel.selectSubtitle(choice) }
                            } label: {
                                HStack {
                                    Text(choice.title)
                                    Spacer()
                                    if viewModel.subtitleChoice == choice {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(themeManager.current.accent)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(8)
                    .frame(minWidth: 200)
                }

                macActionCircleButton(icon: "antenna.radiowaves.left.and.right", label: "Server") {
                    showMacSourcePopover = true
                }
                .popover(isPresented: $showMacSourcePopover) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Server Stream")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.top, 6)
                        ForEach([
                            ("HiAnime", StreamResolver.PreferredServer.hianime),
                            ("HiAnimes.se", StreamResolver.PreferredServer.hianimesSe),
                            ("AniChan", StreamResolver.PreferredServer.anichan),
                            ("Otakudesu", StreamResolver.PreferredServer.otakudesu)
                        ], id: \.0) { label, srv in
                            Button {
                                viewModel.switchServer(srv)
                                showMacSourcePopover = false
                            } label: {
                                HStack {
                                    Text(label)
                                    Spacer()
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(8)
                    .frame(minWidth: 160)
                }

                macActionCircleButton(icon: "list.bullet", label: "Episode") {
                    showMacEpisodePopover = true
                }
                .popover(isPresented: $showMacEpisodePopover) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Pilih Episode")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.top, 6)
                            ForEach(episodes.indices, id: \.self) { idx in
                                let ep = episodes[idx]
                                Button {
                                    showMacEpisodePopover = false
                                    viewModel.switchEpisode(to: idx)
                                } label: {
                                    HStack {
                                        Text("Ep \(ep.number)\(ep.title.isEmpty ? "" : " — \(ep.title)")")
                                            .lineLimit(1)
                                        Spacer()
                                        if idx == viewModel.currentIndex {
                                            Image(systemName: "checkmark")
                                                .foregroundStyle(themeManager.current.accent)
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(8)
                    }
                    .frame(width: 280, height: min(360, CGFloat(episodes.count) * 38 + 44))
                }

                if viewModel.hasNextEpisode {
                    Button { viewModel.playNextEpisode() } label: {
                        Label("Berikutnya", systemImage: "forward.end.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .frame(height: 38)
                            .background(.white.opacity(0.18), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 12)

                // Volume + Timestamp di kanan bawah (ala Nuvio)
                HStack(spacing: 8) {
                    Button {
                        macVolume = macVolume > 0 ? 0 : 1
                        viewModel.player.volume = macVolume
                    } label: {
                        Image(systemName: macVolume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)

                    Slider(
                        value: Binding(
                            get: { Double(macVolume) },
                            set: {
                                macVolume = Float($0)
                                viewModel.player.volume = macVolume
                            }),
                        in: 0...1
                    )
                    .tint(.white)
                    .frame(width: 90)
                }

                Text("\(formatTime(isScrubbing ? scrubberValue : viewModel.currentTime)) / \(formatTime(viewModel.duration))")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
    }

    private func macActionCircleButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(.black.opacity(0.45), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }

    private func toggleMacFullscreen() {
        guard let nsAppClass = NSClassFromString("NSApplication") as? NSObject.Type,
              let sharedApp = nsAppClass.value(forKey: "sharedApplication") as? NSObject else { return }
        let targetWindow = (sharedApp.value(forKey: "keyWindow") as? NSObject)
            ?? (sharedApp.value(forKey: "windows") as? [NSObject])?.first
        targetWindow?.perform(NSSelectorFromString("toggleFullScreen:"), with: nil)
    }
    #endif

    private var playbackControls: some View {
        HStack(spacing: 44) {
            Button { viewModel.seekBy(-10) } label: {
                Image(systemName: "gobackward.10")
                    .font(.system(size: 23, weight: .medium))
                    .frame(width: 54, height: 54)
                    .background(.black.opacity(0.35), in: Circle())
            }
            .accessibilityLabel("Mundur 10 detik")

            Button { viewModel.togglePlayPause() } label: {
                Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .frame(width: 64, height: 64)
                    .background(.white.opacity(0.2), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.28), lineWidth: 1))
            }
            .accessibilityLabel(viewModel.isPlaying ? "Jeda" : "Putar")

            Button { viewModel.seekBy(10) } label: {
                Image(systemName: "goforward.10")
                    .font(.system(size: 23, weight: .medium))
                    .frame(width: 54, height: 54)
                    .background(.black.opacity(0.35), in: Circle())
            }
            .accessibilityLabel("Maju 10 detik")
        }
        .foregroundStyle(.white)
        .buttonStyle(.plain)
    }

    private var timelineControls: some View {
        HStack(spacing: 10) {
            Text(formatTime(isScrubbing ? scrubberValue : viewModel.currentTime))
                .frame(minWidth: 38, alignment: .leading)
            Slider(
                value: Binding(
                    get: { isScrubbing ? scrubberValue : viewModel.currentTime },
                    set: { scrubberValue = $0 }),
                in: 0...max(viewModel.duration, 1),
                onEditingChanged: { editing in
                    if editing {
                        scrubberValue = viewModel.currentTime
                        isScrubbing = true
                    } else {
                        viewModel.seek(to: scrubberValue)
                        isScrubbing = false
                    }
                })
                .tint(.white)
                .disabled(viewModel.duration <= 0)
            Text("-\(formatTime(max(0, viewModel.duration - viewModel.currentTime)))")
                .frame(minWidth: 42, alignment: .trailing)
        }
        .font(.system(size: 12, weight: .medium, design: .rounded))
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.black.opacity(0.32), in: Capsule())
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button { closePlayer() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(.black.opacity(0.52), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tutup player")

            VStack(alignment: .leading, spacing: 2) {
                Text(anime.displayTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .foregroundStyle(.white)
                if !currentEpisodeTitle.isEmpty {
                    Text(currentEpisodeTitle)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .foregroundStyle(.white.opacity(0.9))
                }
                Text("Episode \(viewModel.currentEpisode.number)" +
                     (viewModel.currentServerName.isEmpty ? "" : " • \(viewModel.currentServerName)"))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: lockVideoControls) {
                Image(systemName: "lock.open.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(.black.opacity(0.52), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Kunci kontrol video")

            if pictureInPictureController.isSupported {
                Button {
                    pictureInPictureController.start()
                } label: {
                    Image(systemName: "pip.enter")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(pictureInPictureController.isPossible ? 1 : 0.45))
                        .frame(width: 42, height: 42)
                        .background(.black.opacity(0.52), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!pictureInPictureController.isPossible)
                .accessibilityLabel("Mulai Picture in Picture")
            }

            videoScalingMenu
            sourceMenu
            speedMenu
            subtitleMenu
            episodeMenu
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var videoScalingMenu: some View {
        Menu {
            Section("Ukuran video") {
                ForEach(VideoScalingMode.allCases, id: \.self) { mode in
                    Button {
                        videoScalingModeRaw = mode.rawValue
                    } label: {
                        Label(mode.title,
                              systemImage: videoScalingMode == mode ? "checkmark" : "circle")
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "aspectratio")
                Text(videoScalingMode.shortTitle)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(height: 42)
            .background(.black.opacity(0.52), in: Capsule())
        }
        .accessibilityLabel("Ukuran video: \(videoScalingMode.shortTitle)")
    }

    private var sourceMenu: some View {
        Menu {
            Button("HiAnime") { viewModel.switchServer(.hianime) }
            Button("HiAnimes.se") { viewModel.switchServer(.hianimesSe) }
            Button("AniChan") { viewModel.switchServer(.anichan) }
            Button("Otakudesu") { viewModel.switchServer(.otakudesu) }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                Text("Server")
            }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .frame(height: 42)
                .background(.black.opacity(0.52), in: Capsule())
        }
        .accessibilityLabel("Pilih sumber video")
    }

    private var speedMenu: some View {
        Menu {
            ForEach(speeds, id: \.self) { speed in
                Button {
                    viewModel.setSpeed(speed)
                } label: {
                    HStack {
                        Text("\(speed, specifier: "%.2g")×")
                        Spacer()
                        if viewModel.playbackSpeed == speed {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            Text("\(viewModel.playbackSpeed, specifier: "%.2g")×")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .frame(height: 42)
                .background(.black.opacity(0.52), in: Capsule())
        }
        .accessibilityLabel("Kecepatan pemutaran")
    }

    private var subtitleMenu: some View {
        Menu {
            ForEach(PlayerViewModel.SubtitleChoice.allCases, id: \.self) { choice in
                Button {
                    Task { await viewModel.selectSubtitle(choice) }
                } label: {
                    HStack {
                        Text(choice.title)
                        Spacer()
                        if viewModel.subtitleChoice == choice {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "text.bubble")
                Text(viewModel.subtitleChoice.shortTitle)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(height: 42)
            .background(.black.opacity(0.52), in: Capsule())
        }
        .accessibilityLabel("Pilih subtitle: \(viewModel.subtitleChoice.title)")
    }

    private var episodeMenu: some View {
        Menu {
            Button("Episode sebelumnya") { viewModel.playPreviousEpisode() }
                .disabled(!viewModel.hasPreviousEpisode)
            Button("Episode berikutnya") { viewModel.playNextEpisode() }
                .disabled(!viewModel.hasNextEpisode)
        } label: {
            Image(systemName: "ellipsis.circle.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(.black.opacity(0.52), in: Circle())
        }
        .accessibilityLabel("Navigasi episode")
    }

    private func videoStageSize(in container: CGSize) -> CGSize {
        guard container.width > 0, container.height > 0 else { return container }
        guard videoScalingMode == .fit else { return container }

        let size = viewModel.videoSize
        let ratio = size.width > 0 && size.height > 0
            ? size.width / size.height
            : 16.0 / 9.0
        if container.width / container.height > ratio {
            return CGSize(width: container.height * ratio, height: container.height)
        }
        return CGSize(width: container.width, height: container.width / ratio)
    }

    private func migrateVideoScalingMode() {
        guard !didMigrateVideoScalingMode else { return }
        if UserDefaults.standard.bool(forKey: "player_video_aspect_fill") {
            videoScalingModeRaw = VideoScalingMode.fill.rawValue
        }
        didMigrateVideoScalingMode = true
    }

    private func closePlayer() {
        viewModel.pauseForBackground()
        dismiss()
    }

    private func lockVideoControls() {
        hideControlsTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            isVideoLocked = true
            controlsVisible = false
        }
    }

    private func unlockVideoControls() {
        isVideoLocked = false
        revealControlsAndScheduleHide()
    }

    private func adjustPlayback(_ gesture: DragGesture.Value, in size: CGSize) {
        guard !isVideoLocked, size.height > 0,
              abs(gesture.translation.height) > abs(gesture.translation.width) else { return }

        if !isAdjustingVideo {
            isAdjustingVideo = true
            activeGestureControl = gesture.startLocation.x < size.width / 2 ? .brightness : .volume
            gestureStartValue = activeGestureControl == .brightness
                ? UIScreen.main.brightness
                : CGFloat(viewModel.player.volume)
            gestureValue = gestureStartValue
        }

        guard let activeGestureControl else { return }
        gestureHUDTask?.cancel()
        let change = -gesture.translation.height / size.height * 0.8
        gestureValue = min(max(gestureStartValue + change, 0), 1)
        switch activeGestureControl {
        case .brightness:
            UIScreen.main.brightness = gestureValue
        case .volume:
            viewModel.player.volume = Float(gestureValue)
        }
    }

    private func finishPlaybackAdjustment() {
        guard isAdjustingVideo else { return }
        isAdjustingVideo = false
        gestureHUDTask?.cancel()
        gestureHUDTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                activeGestureControl = nil
            }
            gestureHUDTask = nil
        }
    }

    private func toggleControls() {
        guard !isVideoLocked else { return }
        if controlsVisible {
            hideControlsTask?.cancel()
            withAnimation(.easeInOut(duration: 0.2)) {
                controlsVisible = false
            }
        } else {
            revealControlsAndScheduleHide()
        }
    }

    private func revealControlsAndScheduleHide() {
        withAnimation(.easeInOut(duration: 0.2)) {
            controlsVisible = true
        }
        hideControlsTask?.cancel()
        guard viewModel.isPlaying else { return }
        hideControlsTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled, viewModel.isPlaying else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                controlsVisible = false
            }
        }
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
