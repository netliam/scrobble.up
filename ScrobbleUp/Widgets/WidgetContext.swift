//
//  WidgetContext.swift
//  scrobble.up
//
//  The data, widget state and actions a widget can use. The renderer only talks to this.
//

import AppKit
import Combine
import MediaRemoteAdapter
import SwiftUI

final class WidgetContext: ObservableObject {
	@Published var hovering = false
	@Published private(set) var trackChanged = false

	fileprivate let appState: AppState
	fileprivate let playerManager: PlayerManager
	private let trackChangedDuration: Double
	private var hideTask: Task<Void, Never>?
	private var cancellables = Set<AnyCancellable>()

	init(
		trackChangedDuration: Double,
		appState: AppState = .shared,
		playerManager: PlayerManager = .shared
	) {
		self.appState = appState
		self.playerManager = playerManager
		self.trackChangedDuration = trackChangedDuration

		appState.objectWillChange
			.merge(with: playerManager.objectWillChange)
			.sink { [weak self] _ in self?.objectWillChange.send() }
			.store(in: &cancellables)

		appState.$currentTrack
			.map { "\($0.artist)\u{1F}\($0.title)" }
			.removeDuplicates()
			.dropFirst()
			.sink { [weak self] _ in self?.trackDidChange() }
			.store(in: &cancellables)
	}

	deinit {
		hideTask?.cancel()
	}

	var artwork: NSImage {
		appState.currentTrack.image ?? ArtworkManager.shared.placeholder()
	}

	var isPlaying: Bool { appState.playback.isPlaying }

	/// The current track's album, for looking up its moving cover.
	var album: (artist: String, title: String)? {
		let track = appState.currentTrack
		guard let album = track.album, !album.isEmpty, track.artist != "-" else { return nil }
		return (track.artist, album)
	}

	// MARK: - Values

	/// The widget's values as of `date`; position values move with the clock.
	func values(at date: Date) -> Values { Values(context: self, date: date) }

	struct Values: WidgetValues {
		let context: WidgetContext
		let date: Date

		private var playback: AppState.Playback { context.appState.playback }
		// The clock can lag a fresh update by up to a tick; never show time going backwards.
		private var elapsed: TimeInterval { playback.elapsed(at: max(date, playback.updatedAt)) }

		/// 0…1, or 0 when the duration isn't known.
		var progress: Double {
			guard let duration = playback.duration, duration > 0 else { return 0 }
			return min(1, elapsed / duration)
		}

		func string(_ key: String) -> String? {
			let track = context.appState.currentTrack
			switch key {
			case "track.title": return track.title
			case "track.artist": return track.artist
			case "track.album": return track.album
			case "track.elapsed": return Self.time(elapsed)
			case "track.duration": return playback.duration.map(Self.time)
			case "track.remaining": return playback.duration.map { "-" + Self.time($0 - elapsed) }
			case "player.name": return context.playerName
			default: return nil
			}
		}

		func bool(_ key: String) -> Bool {
			switch key {
			case "track.loved": context.playerManager.isCurrentTrackFavorited
			case "player.isPlaying": playback.isPlaying
			case "hovering": context.hovering
			case "trackChanged": context.trackChanged
			case "canLove": context.canLove
			default: false
			}
		}

		/// "3:07", or "1:02:07" past an hour.
		static func time(_ seconds: TimeInterval) -> String {
			let total = max(0, Int(seconds.rounded(.down)))
			let (hours, minutes, secs) = (total / 3600, total / 60 % 60, total % 60)
			return hours > 0
				? String(format: "%d:%02d:%02d", hours, minutes, secs)
				: String(format: "%d:%02d", minutes, secs)
		}
	}

	private var playerBundleURL: URL? {
		guard let source = appState.currentActivePlayer, source != .other else { return nil }
		return NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.rawValue)
	}

	/// Looked up once per player: widgets read it on every one-second tick.
	private var cachedPlayerName: (source: MusicSource?, name: String?)?

	fileprivate var playerName: String? {
		let source = appState.currentActivePlayer
		if let cachedPlayerName, cachedPlayerName.source == source { return cachedPlayerName.name }
		let name = playerBundleURL.flatMap {
			Bundle(url: $0)?.object(forInfoDictionaryKey: "CFBundleName") as? String
		}
		cachedPlayerName = (source, name)
		return name
	}

	fileprivate var canLove: Bool {
		let source = appState.currentActivePlayer
		return source == .appleMusic || source == .spotify
			|| UserDefaults.standard.get(\.lastFmEnabled)
			|| UserDefaults.standard.get(\.listenBrainzEnabled)
	}

	// MARK: - Actions

	func perform(_ action: WidgetAction) {
		let track = appState.currentTrack
		switch action {
		case .love:
			Task { await playerManager.setFavoriteState() }
		case .openTrackPage:
			Task {
				await LinkManager.shared.openTrack(
					artist: track.artist, track: track.title, album: track.album)
			}
		case .openArtistPage:
			Task { await LinkManager.shared.openArtist(artist: track.artist) }
		case .copyTrack:
			NSPasteboard.general.clearContents()
			NSPasteboard.general.setString("\(track.artist) — \(track.title)", forType: .string)
			NotificationsController.shared.infoCopied()
		case .playPause:
			MediaRemoteManager.shared.mediaController.togglePlayPause()
			appState.playback.apply(isPlaying: !appState.playback.isPlaying)
		case .next:
			MediaRemoteManager.shared.mediaController.nextTrack()
		case .previous:
			MediaRemoteManager.shared.mediaController.previousTrack()
		case .openPlayer:
			if let url = playerBundleURL {
				NSWorkspace.shared.openApplication(at: url, configuration: .init())
			}
		}
	}

	// MARK: - Track changes

	private func trackDidChange() {
		hideTask?.cancel()
		withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { trackChanged = true }

		hideTask = Task { [weak self, trackChangedDuration] in
			try? await Task.sleep(for: .seconds(trackChangedDuration))
			guard !Task.isCancelled else { return }
			withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { self?.trackChanged = false }
		}
	}
}
