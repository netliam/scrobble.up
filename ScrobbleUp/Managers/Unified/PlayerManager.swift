//
//  PlayerManager.swift
//  ScrobbleUp
//
//  Created by Liam Smith-Gales on 1/1/26.
//

import AppKit
import Combine
import Foundation

extension Notification.Name {
	static let currentTrackFavoriteStateChanged = Notification.Name(
		"currentTrackFavoriteStateChanged")
}

@MainActor
final class PlayerManager: ObservableObject {

	static let shared = PlayerManager()

	// MARK: - Dependencies

	private var appState: AppState { .shared }
	private let lastFm: LastFmManager = .shared
	private let listenBrainz: ListenBrainzManager = .shared
	private let appleMusic: AppleMusicManager = .shared
	private let notifications: NotificationsController = .shared

	// MARK: - Published State

	@Published private(set) var isCurrentTrackFavorited: Bool = false

	// MARK: - Current Track Cache

	private var favoriteState = TrackFavoriteState()
	private var currentTrackKey: String?

	private init() {}

	// MARK: - Public API

	func setFavoriteState(favorited: Bool? = nil, title: String? = nil, artist: String? = nil) async
	{
		let track = appState.currentTrack
		let isCurrentTrack = title == nil || artist == nil
		let trackTitle = title ?? track.title
		let trackArtist = artist ?? track.artist

		guard !trackTitle.isEmpty, trackTitle != "-" else { return }

		let key = makeTrackKey(artist: trackArtist, title: trackTitle)
		// The song can change during the network calls; only the song asked about gets the result.
		var stillCurrent: Bool { isCurrentTrack && key == playingKey }
		let targetFavorited = favorited ?? !isCurrentTrackFavorited
		var anySuccess = false

		if UserDefaults.standard.get(\.syncLikes) && isCurrentTrack {
			if await appleMusic.ensureAuthorization() {
				anySuccess = await appleMusic.setFavorite(targetFavorited, track: track) || anySuccess
			}
		}

		if UserDefaults.standard.get(\.lastFmEnabled) && lastFm.username != nil {
			do {
				if targetFavorited {
					try await lastFm.loveTrack(track: trackTitle, artist: trackArtist)
				} else {
					try await lastFm.unloveTrack(track: trackTitle, artist: trackArtist)
				}
				anySuccess = true
				if stillCurrent { favoriteState.lastFm = targetFavorited }
			} catch {
				print("Last.fm love/unlove error: \(error.localizedDescription)")
			}
		}

		if UserDefaults.standard.get(\.listenBrainzEnabled) && listenBrainz.username != nil {
			do {
				if targetFavorited {
					try await listenBrainz.feedback.loveTrack(artist: trackArtist, track: trackTitle)
				} else {
					try await listenBrainz.feedback.unloveTrack(artist: trackArtist, track: trackTitle)
				}
				anySuccess = true
				if stillCurrent { favoriteState.listenBrainz = targetFavorited }
			} catch {
				print("ListenBrainz love/unlove error: \(error.localizedDescription)")
			}
		}

		guard anySuccess else { return }
		notifications.favoriteTrack(
			trackName: trackTitle,
			favorited: targetFavorited,
			artwork: isCurrentTrack ? track.image : nil
		)

		if stillCurrent {
			isCurrentTrackFavorited = targetFavorited
			favoriteState.local = targetFavorited

			NotificationCenter.default.post(
				name: .currentTrackFavoriteStateChanged,
				object: nil,
				userInfo: [
					"isFavorited": targetFavorited, "artist": trackArtist, "title": trackTitle,
				]
			)
		}
	}

	func fetchFavoriteState(title: String? = nil, artist: String? = nil) async -> TrackFavoriteState
	{
		let track = appState.currentTrack
		let isCurrentTrack = title == nil || artist == nil
		let trackTitle = title ?? track.title
		let trackArtist = artist ?? track.artist

		if isCurrentTrack && (trackTitle.isEmpty || trackTitle == "-") {
			resetFavoriteState()
			return TrackFavoriteState()
		}

		let trackKey = makeTrackKey(artist: trackArtist, title: trackTitle)

		if isCurrentTrack {
			if trackKey == currentTrackKey {
				return favoriteState
			}
			currentTrackKey = trackKey
		}

		var newState = TrackFavoriteState()

		if UserDefaults.standard.get(\.lastFmEnabled) && lastFm.username != nil {
			newState.lastFm = await lastFm.isTrackLoved(artist: trackArtist, track: trackTitle)
		}

		if UserDefaults.standard.get(\.listenBrainzEnabled) && listenBrainz.username != nil {
			newState.listenBrainz = await listenBrainz.feedback.isTrackLoved(
				artist: trackArtist, track: trackTitle)
		}

		if UserDefaults.standard.get(\.syncLikes) && isCurrentTrack {
			newState.appleMusic = await appleMusic.currentFavoriteState(track: track) ?? false
		}

		// A skip during the lookups starts a lookup for the new song; this one is stale.
		if isCurrentTrack && trackKey == playingKey && trackKey == currentTrackKey {
			favoriteState = newState
			isCurrentTrackFavorited = newState.isFavoritedOnAnyService
		}

		return newState
	}

	private var playingKey: String {
		makeTrackKey(artist: appState.currentTrack.artist, title: appState.currentTrack.title)
	}

	func fetchFavoriteStateForCurrentTrack() async {
		_ = await fetchFavoriteState()
	}

	func bringPlayerToFront() {
		guard let bundleID = appState.currentActivePlayer?.rawValue else { return }

		let script = """
			tell application id "\(bundleID)"
			    activate
			    reopen
			end tell
			"""

		Task {
            try await AppleScriptHelper.executeVoid(script)
		}
	}

	// MARK: - Private Helpers

	private func resetFavoriteState() {
		favoriteState = .init()
		isCurrentTrackFavorited = false
	}

	private func makeTrackKey(artist: String, title: String) -> String {
		"\(artist.lowercased())|\(title.lowercased())"
	}
}
