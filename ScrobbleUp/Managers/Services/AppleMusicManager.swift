//
//  AppleMusicManager.swift
//  ScrobbleUp
//
//  Created by Liam Smith-Gales on 12/27/25.
//

import AppKit
import Combine
import Foundation
import MusadoraKit
import MusicKit

@MainActor
final class AppleMusicManager: ObservableObject {
	static let shared = AppleMusicManager()

	private init() {}
	private var observer: NSObjectProtocol?

	private var cachedSong: Song?
	private var cachedTrackKey: String?

	var isAuthorized: Bool {
		MusicAuthorization.currentStatus == .authorized
	}

	var isRunning: Bool {
		!NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty
	}

	// MARK: - Authorization

	func requestAuthorization() async -> Bool {
		let status = await MusicAuthorization.request()
		return status == .authorized
	}

	func ensureAuthorization() async -> Bool {
		if isAuthorized {
			return true
		}
		return await requestAuthorization()
	}

	// MARK: - Now Playing Notifications

	func start(handler: @escaping (MusicInfo) -> Void) {
		stop()
		observer = DistributedNotificationCenter.default.addObserver(
			forName: NSNotification.Name("com.apple.Music.playerInfo"),
			object: nil,
			queue: .main
		) { [weak self] note in
			Task { @MainActor [weak self] in
				guard let self else { return }

				let info = note.userInfo ?? [:]
				let stateString = info["Player State"] as? String ?? ""
				let name = info["Name"] as? String
				let artist = info["Artist"] as? String
				let album = info["Album"] as? String
				let durationMs = info["Total Time"] as? Int

				let musicState: MusicState? =
					switch stateString {
					case "Playing": .playing
					case "Paused": .paused
					case "Stopped": .stopped
					default: nil
					}

				let musicInfo = MusicInfo(
					state: musicState,
					title: name,
					artist: artist,
					album: album,
					duration: durationMs,
					source: .appleMusic
				)

				// Hand the event on first so a slow catalog search can't delay or reorder it.
				handler(musicInfo)

				if let title = name, let artist = artist, !title.isEmpty {
					await self.prefetchSong(title: title, artist: artist, album: album)
				}
			}
		}
	}

	func stop() {
		if let obs = observer {
			DistributedNotificationCenter.default.removeObserver(obs)
			observer = nil
		}
	}

	// MARK: - Prefetching

	private func prefetchSong(title: String, artist: String, album: String?) async {
		let key = "\(artist.lowercased())|\(title.lowercased())"

		// Only liking uses the catalog song, so don't search for everyone on every event.
		guard UserDefaults.standard.get(\.syncLikes), isAuthorized, key != cachedTrackKey else {
			return
		}

		// Claim the key first, so a song that isn't in the catalog is searched once per track,
		// not on every play, pause and seek. Liking it still searches again.
		cachedTrackKey = key
		cachedSong = nil
		let song = await findSong(title: title, artist: artist, album: album)
		if cachedTrackKey == key { cachedSong = song }
	}

	// MARK: - Favorites

	func setFavorite(_ favorite: Bool, track: AppState.CurrentTrack) async -> Bool {
		guard isAuthorized,
			!track.title.isEmpty,
			track.title != "-"
		else {
			return false
		}

		let key = "\(track.artist.lowercased())|\(track.title.lowercased())"

		let song: Song?
		if key == cachedTrackKey, let cached = cachedSong {
			song = cached
		} else {
			song = await findSong(title: track.title, artist: track.artist, album: track.album)
			if let song {
				cachedSong = song
				cachedTrackKey = key
			}
		}

		guard let song else {
			print("Could not find song: \(track.title) by \(track.artist)")
			return false
		}

		return await setFavorite(favorite, for: song)
	}

	func setFavorite(_ favorite: Bool, for song: Song) async -> Bool {
		do {
			if favorite {
				_ = try await MCatalog.addRating(for: song, rating: .like)
			} else {
				_ = try await MCatalog.deleteRating(for: song)
			}
			return true
		} catch {
			print("Failed to set favorite: \(error)")
			return false
		}
	}

	func currentFavoriteState(track: AppState.CurrentTrack) async -> Bool? {
		guard isAuthorized,
			!track.title.isEmpty,
			track.title != "-"
		else {
			return nil
		}

		let key = "\(track.artist.lowercased())|\(track.title.lowercased())"

		let song: Song?
		if key == cachedTrackKey, let cached = cachedSong {
			song = cached
		} else {
			song = await findSong(title: track.title, artist: track.artist, album: track.album)
			if let foundSong = song {
				cachedSong = foundSong
				cachedTrackKey = key
			}
		}

		guard let song else { return nil }
		return await getFavoriteState(for: song)
	}

	func getFavoriteState(for song: Song) async -> Bool? {
		do {
			let rating = try await MCatalog.getRating(for: song)
			return rating.value == .like
		} catch {
			return false
		}
	}

	// MARK: - Search

	private func findSong(title: String, artist: String, album: String?) async -> Song? {
		do {
			let searchResponse = try await MCatalog.search(
				for: "\(title) \(artist)",
				types: [.songs],
				limit: 5
			)

			// Only the same title and artist: a likes sync must never land on another song.
			let matches = searchResponse.songs.filter { song in
				song.title.localizedCaseInsensitiveCompare(title) == .orderedSame
					&& song.artistName.localizedCaseInsensitiveCompare(artist) == .orderedSame
			}
			// Prefer the same album; another edition of the song is still the song.
			return matches.first { song in
				album.map { song.albumTitle?.localizedCaseInsensitiveCompare($0) == .orderedSame }
					?? true
			} ?? matches.first
		} catch {
			print("Search failed: \(error)")
			return nil
		}
	}
}
