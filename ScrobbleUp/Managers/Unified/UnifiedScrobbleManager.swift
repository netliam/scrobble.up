import AppKit
import Combine
import CoreData
import Foundation
import LastFM

@MainActor
final class UnifiedScrobbleManager: ObservableObject {
	private let appState: AppState = .shared
	private let lastFm: LastFmManager = .shared
	private let listenBrainz: ListenBrainzManager = .shared
	private let dockIconManager: DockIconManager = .shared
	private let artworkManager: ArtworkManager = .shared
	private let playerManager: PlayerManager = .shared

	private let context: NSManagedObjectContext

	private var currentSource: MusicSource?
	private var currentTrackKey: String?
	private var currentStartDate: Date?
	private var currentDuration: Int?
	private var currentEntry: LogEntry?
	/// True once the current track shows artwork from the player rather than a cache or online lookup.
	private var hasLocalArtwork = false
	private var playTime = PlayTime()
	private var didScrobble = false
	private var scrobbleTimer: Timer?
	private var isRetrying = false

	init(context: NSManagedObjectContext) {
		self.context = context
		Task { await retryFailedScrobbles() }
	}

	func handle(_ nowPlaying: MusicInfo) {
		// Players may send "stopped" without track info, so handle it before the title check.
		if nowPlaying.state == .stopped {
			if nowPlaying.source != nil && nowPlaying.source == currentSource {
				endCurrentTrack()
			}
			return
		}

		guard let title = nowPlaying.title,
			let artist = nowPlaying.artist,
			let source = nowPlaying.source,
			!title.isEmpty,
			!artist.isEmpty
		else {
			return
		}

		switch nowPlaying.state {
		case .playing:
			let album = nowPlaying.album
			let duration = max(0, (nowPlaying.duration ?? 0) / 1000)
			let key = "\(artist)|\(title)|\(album ?? "")"

			if key == currentTrackKey && !playTime.isRepeat(duration: duration, at: Date()) {
				// MediaRemote often sends the artwork in a later event for the same track.
				if let artwork = nowPlaying.artwork, !hasLocalArtwork, let entry = currentEntry {
					applyArtwork(artwork, for: entry, isLocal: true)
				}
				updatePlayback(isPlaying: true, elapsed: nowPlaying.elapsed)
				resume()
			} else {
				if currentTrackKey != nil { endCurrentTrack() }
				currentSource = source
				currentTrackKey = key
				currentStartDate = Date()
				currentDuration = duration
				playTime.resume(at: Date())

				let entry = LogEntry.findOrCreate(
					artist: artist,
					title: title,
					album: album,
					source: source.rawValue,
					context: context
				)
				entry.duration = Int32(duration)
				try? context.save()
				currentEntry = entry

				appState.currentTrack.title = title
				appState.currentTrack.artist = artist
				appState.currentTrack.album = album
				appState.playback = .init(
					isPlaying: true,
					duration: duration > 0 ? TimeInterval(duration) : nil,
					elapsed: nowPlaying.elapsed ?? 0)

				loadArtwork(for: entry, playerArtwork: nowPlaying.artwork)

				Task {
					await sendNowPlaying(
						entry: entry,
						artist: artist,
						track: title,
						album: album,
						duration: duration
					)

					await playerManager.fetchFavoriteStateForCurrentTrack()
				}
				scheduleScrobble()
			}

		case .paused:
			guard source == currentSource, playTime.isPlaying else { return }
			updatePlayback(isPlaying: false, elapsed: nowPlaying.elapsed)
			playTime.pause(at: Date())
			cancelTimer()

		default:
			break
		}
	}

	// MARK: - Artwork

	/// How long MediaRemote gets to deliver the cover before the online lookup runs.
	private static let localArtworkWait: Duration = .seconds(3)

	/// Player artwork first: it's local, instant and exact. Online lookup is the last resort.
	private func loadArtwork(for entry: LogEntry, playerArtwork: NSImage?) {
		hasLocalArtwork = false
		// Show the saved cover (or none) right away instead of the previous track's.
		appState.currentTrack.image = artworkManager.getCachedArtwork(
			artist: entry.artist, track: entry.title, album: entry.album)

		if let playerArtwork {
			applyArtwork(playerArtwork, for: entry, isLocal: true)
			return
		}

		Task {
			let deadline = ContinuousClock.now + Self.localArtworkWait
			while ContinuousClock.now < deadline {
				guard currentEntry === entry, !hasLocalArtwork else { return }
				if let artwork = await MediaRemoteManager.shared.fetchCurrentArtwork(
					title: entry.title, artist: entry.artist)
				{
					applyArtwork(artwork, for: entry, isLocal: true)
					return
				}
				try? await Task.sleep(for: .milliseconds(500))
			}

			guard currentEntry === entry, !hasLocalArtwork,
				appState.currentTrack.image == nil
			else { return }
			if let artwork = await artworkManager.fetchArtwork(
				artist: entry.artist, track: entry.title, album: entry.album)
			{
				applyArtwork(artwork, for: entry, isLocal: false)
			}
		}
	}

	private func applyArtwork(_ artwork: NSImage, for entry: LogEntry, isLocal: Bool) {
		guard currentEntry === entry, !hasLocalArtwork else { return }
		hasLocalArtwork = isLocal
		appState.currentTrack.image = artwork

		if isLocal {
			// Saved so the Recently Played menu uses it instead of looking it up online.
			Task {
				await artworkManager.cacheArtwork(
					artwork, artist: entry.artist, track: entry.title, album: entry.album)
			}
		}

		if UserDefaults.standard.get(\.showArtworkInDock) {
			DockIconManager.shared.updateDockIcon(with: artwork)
		}
	}

	private func resume() {
		guard !playTime.isPlaying else { return }  // already playing; duplicate event
		playTime.resume(at: Date())
		scheduleScrobble()
	}

	/// Scrobbles the current track if it played long enough, then clears all track state.
	private func endCurrentTrack() {
		if let duration = currentDuration, duration > 30,
			playTime.played(at: Date()) >= threshold(for: duration)
		{
			fireScrobble()
		}
		cancelTimer()
		currentSource = nil
		currentTrackKey = nil
		currentStartDate = nil
		currentDuration = nil
		currentEntry = nil
		playTime = PlayTime()
		didScrobble = false
		appState.playback = .init()
	}

	/// Players without a position (the per-app readers) keep counting from the last known one.
	private func updatePlayback(isPlaying: Bool, elapsed: TimeInterval?) {
		var playback = appState.playback
		let now = Date()
		playback.elapsed = elapsed ?? playback.elapsed(at: now)
		playback.isPlaying = isPlaying
		playback.updatedAt = now
		appState.playback = playback
	}

	private func threshold(for duration: Int) -> TimeInterval {
		PlayTime.threshold(duration: duration, percent: UserDefaults.standard.get(\.scrobbleTrackAt))
	}

	private var lastFmActive: Bool {
		UserDefaults.standard.get(\.lastFmEnabled) && lastFm.username != nil
	}

	private var listenBrainzActive: Bool {
		UserDefaults.standard.get(\.listenBrainzEnabled) && listenBrainz.username != nil
	}

	// MARK: - Now Playing

	private func sendNowPlaying(
		entry: LogEntry,
		artist: String,
		track: String,
		album: String?,
		duration: Int
	) async {
		var errors: [String] = []
		var anySent = false

		if lastFmActive {
			do {
				try await lastFm.updateNowPlaying(
					artist: artist,
					track: track,
					album: album,
					duration: duration > 0 ? duration : nil
				)
				anySent = true
			} catch {
				errors.append("Last.fm: \(error.localizedDescription)")
			}
		}

		if listenBrainzActive {
			do {
				try await listenBrainz.scrobbling.updateNowPlaying(
					artist: artist,
					track: track,
					album: album,
					duration: duration > 0 ? duration : nil
				)
				anySent = true
			} catch {
				errors.append("ListenBrainz: \(error.localizedDescription)")
			}
		}

		if anySent {
			entry.markNowPlayingSent()
		} else if !errors.isEmpty {
			entry.markNowPlayingFailed(errors.joined(separator: "; "))
		}
	}

	// MARK: - Scrobbling

	/// Sets the timer for the play time still needed; call on start and on every resume.
	private func scheduleScrobble() {
		cancelTimer()
		guard !didScrobble, let duration = currentDuration, duration > 30 else { return }

		let remaining = max(0, threshold(for: duration) - playTime.played(at: Date()))
		scrobbleTimer = Timer.scheduledTimer(
			withTimeInterval: remaining,
			repeats: false
		) { [weak self] _ in
			Task { @MainActor [weak self] in
				self?.fireScrobble()
			}
		}
	}

	private func fireScrobble() {
		guard !didScrobble,
			let start = currentStartDate,
			let duration = currentDuration,
			let entry = currentEntry
		else { return }
		didScrobble = true

		guard lastFmActive || listenBrainzActive else { return }
		entry.date = start  // the retry sends this as the scrobble time
		entry.lastFmPending = lastFmActive
		entry.listenBrainzPending = listenBrainzActive
		entry.save()  // so a quit mid-send still leaves the play pending for the retry

		Task {
			await submitPending(entry, duration: duration)
			if !entry.isUnsent { await retryFailedScrobbles() }
		}
	}

	/// Sends the entry to each service it is still pending on, and records the result.
	/// A service that is pending but now off or signed out is dropped.
	private func submitPending(_ entry: LogEntry, duration: Int) async {
		let timestamp = Int(entry.date.timeIntervalSince1970)
		var errors: [String] = []

		if entry.lastFmPending {
			if lastFmActive {
				do {
					try await lastFm.scrobble(
						artist: entry.artist,
						track: entry.title,
						timestamp: timestamp,
						album: entry.album,
						duration: duration
					)
					entry.lastFmPending = false
				} catch {
					errors.append("Last.fm: \(error.localizedDescription)")
					if Self.isRejected(error) { entry.lastFmPending = false }
				}
			} else {
				entry.lastFmPending = false
			}
		}

		if entry.listenBrainzPending {
			if listenBrainzActive {
				do {
					try await listenBrainz.scrobbling.scrobble(
						artist: entry.artist,
						track: entry.title,
						timestamp: timestamp,
						album: entry.album,
						duration: duration
					)
					entry.listenBrainzPending = false
				} catch {
					errors.append("ListenBrainz: \(error.localizedDescription)")
					if Self.isRejected(error) { entry.listenBrainzPending = false }
				}
			} else {
				entry.listenBrainzPending = false
			}
		}

		if errors.isEmpty {
			entry.markScrobbled()
		} else {
			entry.markScrobbleFailed(errors.joined(separator: "; "))
		}
	}

	/// The service turned this play down for good (bad data), so resending it can't help.
	/// It stays marked failed with the error, but no longer holds up the retry.
	nonisolated static func isRejected(_ error: Error) -> Bool {
		switch error {
		case LastFMError.LastFMServiceError(let type, _):
			return type == .InvalidParameters || type == .InvalidResourceSpecified
		case ListenBrainzError.apiError(let statusCode, _):
			return (400..<500).contains(statusCode)
		default:
			return false
		}
	}

	/// Sends `entries` in order and stops at the first one still unsent (likely offline).
	static func resend(_ entries: [LogEntry], submit: (LogEntry) async -> Void) async {
		for entry in entries {
			await submit(entry)
			if entry.isUnsent { break }
		}
	}

	/// Resends failed scrobbles, oldest first. Stops at the first failure (likely still offline).
	// shortcut: only runs at launch and after a successful scrobble, not when the network comes back.
	func retryFailedScrobbles() async {
		guard !isRetrying else { return }
		isRetrying = true
		defer { isRetrying = false }

		let cutoff = LogEntry.retryCutoff()
		let failed = LogEntry.fetchUnsent(context: context).reversed().filter { $0.date > cutoff }
		await Self.resend(failed) { await submitPending($0, duration: Int($0.duration)) }
	}

	private func cancelTimer() {
		scrobbleTimer?.invalidate()
		scrobbleTimer = nil
	}
}
