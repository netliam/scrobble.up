//
//  LastFmManager.swift
//  ScrobbleUp
//
//  Created by Liam Smith-Gales on 12/25/25.
//

import AppKit
import Combine
import Foundation
import LastFM

@MainActor
final class LastFmManager: ObservableObject {

	// MARK: - Singleton

	static let shared = LastFmManager()

	// MARK: - Published Properties

	@Published private(set) var username: String?

	// MARK: - Properties

	var sessionKey: String?

	/// The user's own API account. Last.fm needs a Pro subscription to create one,
	/// so without it every Last.fm feature is off.
	private(set) var apiKey: String?
	private var lastFM: LastFM?
	private let api = "https://ws.audioscrobbler.com/2.0/"

	private enum Key {
		static let apiKey = "lastfm_apiKey"
		static let apiSecret = "lastfm_apiSecret"
		static let sessionKey = "lastfm_sessionKey"
		static let username = "lastfm_username"
	}

	// MARK: - Initialization

	private init() {
		let keychain = KeychainHelper.shared
		guard let apiKey = keychain.get(Key.apiKey), let apiSecret = keychain.get(Key.apiSecret)
		else {
			// A session from before personal API keys was issued to the old shared key
			// and can't be used with any other key.
			signOut()
			return
		}
		self.apiKey = apiKey
		self.lastFM = LastFM(apiKey: apiKey, apiSecret: apiSecret)
		self.sessionKey = keychain.get(Key.sessionKey)
		self.username = keychain.get(Key.username)
	}

	// MARK: - Authentication Functions

	/// Last.fm's desktop sign-in: gets a token, opens the approval page in the browser,
	/// then waits until the user approves it there. The key and secret are saved only
	/// once sign-in succeeds. Cancel the calling task to stop waiting.
	func signIn(apiKey: String, apiSecret: String) async throws {
		let client = LastFM(apiKey: apiKey, apiSecret: apiSecret)
		let token = try await client.Auth.getToken()

		var page = URLComponents(string: "https://www.last.fm/api/auth/")!
		page.queryItems = [
			URLQueryItem(name: "api_key", value: apiKey),
			URLQueryItem(name: "token", value: token),
		]
		NSWorkspace.shared.open(page.url!)

		let session = try await waitForApproval(client: client, token: token)

		let keychain = KeychainHelper.shared
		keychain.set(apiKey, for: Key.apiKey)
		keychain.set(apiSecret, for: Key.apiSecret)
		keychain.set(session.key, for: Key.sessionKey)
		keychain.set(session.name, for: Key.username)
		self.apiKey = apiKey
		self.lastFM = client
		self.sessionKey = session.key
		self.username = session.name
	}

	/// Asks for the session every 3 seconds until the user approves the token.
	// shortcut: gives up after 10 minutes; Last.fm tokens last 60, so a slow user just retries.
	private func waitForApproval(client: LastFM, token: String) async throws -> ServiceSession {
		let deadline = Date().addingTimeInterval(10 * 60)
		while true {
			do {
				return try await client.Auth.getSession(token: token)
			} catch LastFMError.LastFMServiceError(.UnauthorizedTokn, _) where Date() < deadline {
				try await Task.sleep(for: .seconds(3))  // not approved yet
			}
		}
	}

	/// Signs out but keeps the API key and secret, so signing in again needs no setup.
	func signOut() {
		sessionKey = nil
		username = nil
		KeychainHelper.shared.remove(Key.sessionKey)
		KeychainHelper.shared.remove(Key.username)
	}

	/// The saved API key and secret, to prefill the setup form.
	func savedCredentials() -> (apiKey: String, apiSecret: String)? {
		guard let key = KeychainHelper.shared.get(Key.apiKey),
			let secret = KeychainHelper.shared.get(Key.apiSecret)
		else { return nil }
		return (key, secret)
	}

	// MARK: - Track Functions

	func updateNowPlaying(
		artist: String,
		track: String,
		album: String?,
		duration: Int?
	) async throws {
		guard let sk = sessionKey, let lastFM else { return }
		guard let duration = duration else { return }

		let trackNowPlayingParams = TrackNowPlayingParams(
			artist: artist,
			track: track,
			album: album,
			duration: UInt(duration)
		)

		_ = try await lastFM.Track.updateNowPlaying(
			params: trackNowPlayingParams,
			sessionKey: sk
		)
	}

	func scrobble(
		artist: String,
		track: String,
		timestamp: Int,
		album: String?,
		duration: Int?
	) async throws {
		guard let sk = sessionKey, let lastFM else { return }
		guard let duration = duration else { return }

		var scrobbleParams = ScrobbleParams()

		let scrobbleParamItem = ScrobbleParamItem(
			artist: artist,
			track: track,
			timestamp: UInt(timestamp),
			album: album,
			duration: UInt(duration)
		)
		try scrobbleParams.addItem(item: scrobbleParamItem)

		_ = try await lastFM.Track.scrobble(params: scrobbleParams, sessionKey: sk)
	}

	func fetchTrackInfo(artist: String, track: String) async -> TrackInfo? {
		let trackInfoParams = TrackInfoParams(artist: artist, track: track)

		return try? await lastFM?.Track.getInfo(params: trackInfoParams)
	}

	func loveTrack(track: String, artist: String) async throws {
		guard let sessionKey = sessionKey, let lastFM else { return }

		let loveTrackParams = TrackParams(track: track, artist: artist)

		try await lastFM.Track.love(params: loveTrackParams, sessionKey: sessionKey)
	}

	func unloveTrack(track: String, artist: String) async throws {
		guard let sessionKey = sessionKey, let lastFM else { return }

		let unloveTrackParams = TrackParams(track: track, artist: artist)

		try await lastFM.Track.unlove(params: unloveTrackParams, sessionKey: sessionKey)
	}

	func isTrackLoved(artist: String, track: String) async -> Bool {
		guard let username = username, let apiKey else { return false }

		var components = URLComponents(string: api)!
		components.queryItems = [
			URLQueryItem(name: "method", value: "track.getInfo"),
			URLQueryItem(name: "api_key", value: apiKey),
			URLQueryItem(name: "artist", value: artist),
			URLQueryItem(name: "track", value: track),
			URLQueryItem(name: "username", value: username),
			URLQueryItem(name: "format", value: "json"),
		]

		guard let url = components.url else { return false }

		do {
			let (data, _) = try await URLSession.shared.data(from: url)
			let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
			let trackData = json?["track"] as? [String: Any]

			if let userloved = trackData?["userloved"] as? String {
				return userloved == "1"
			}
			return false
		} catch {
			print("Error checking track love state: \(error)")
			return false
		}
	}

	func fetchSimilarTracks(artist: String, track: String, autocorrect: Bool, limit: Int) async
		-> [TrackSimilar]?
	{
		let trackSimilarParams = TrackSimilarParams(
			track: track, artist: artist, autocorrect: autocorrect, limit: UInt(limit))

		return (try? await lastFM?.Track.getSimilar(params: trackSimilarParams)).map { Array($0.items) }
	}

	// MARK: - Artist Functions

	func fetchArtistInfo(artist: String, autocorrect: Bool = true) async -> ArtistInfo? {
		let artistInfoParams = ArtistInfoParams(
			term: artist, criteria: .artist, autocorrect: autocorrect)

		return try? await lastFM?.Artist.getInfo(params: artistInfoParams)
	}

	func fetchSimilarArtists(artist: String, autocorrect: Bool, limit: Int) async
		-> [ArtistSimilar]?
	{
		let artistSimilarParams = ArtistSimilarParams(
			artist: artist, autocorrect: autocorrect, limit: UInt(limit))

		return (try? await lastFM?.Artist.getSimilar(params: artistSimilarParams)).map { Array($0.items) }
	}

	// MARK: - Album Functions

	func fetchAlbumInfo(artist: String, album: String) async -> AlbumInfo? {
		let albumInfoParams = AlbumInfoParams(artist: artist, album: album)

		return try? await lastFM?.Album.getInfo(params: albumInfoParams)
	}

	// MARK: - User Functions

	func fetchUserInfo() async -> UserInfo? {
		guard let sessionKey = sessionKey else { return nil }
		return try? await lastFM?.User.getInfo(sessionKey: sessionKey)
	}

	func fetchLovedTracksCount() async -> UInt {
		guard let username = username, let apiKey else { return 0 }

		var components = URLComponents(string: api)!
		components.queryItems = [
			URLQueryItem(name: "method", value: "user.getLovedTracks"),
			URLQueryItem(name: "api_key", value: apiKey),
			URLQueryItem(name: "user", value: username),
			URLQueryItem(name: "limit", value: "1"),
			URLQueryItem(name: "format", value: "json"),
		]

		guard let url = components.url else { return 0 }

		do {
			let (data, _) = try await URLSession.shared.data(from: url)
			let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
			let lovedtracks = json?["lovedtracks"] as? [String: Any]
			let attr = lovedtracks?["@attr"] as? [String: Any]

			if let totalString = attr?["total"] as? String, let total = UInt(totalString) {
				return total
			}
			return 0
		} catch {
			print("Error fetching loved tracks count: \(error)")
			return 0
		}
	}

	func fetchRecentTracks(limit: Int = 30) async throws -> [RecentTrack?] {
		let recentTrackParams = RecentTracksParams(user: username ?? "", limit: UInt(limit))

		return (try? await lastFM?.User.getRecentTracks(params: recentTrackParams)).map { Array($0.items) } ?? []
	}

	func fetchTopAlbums(period: TopAlbumPeriod, limit: Int = 9) async -> [UserTopAlbum]? {
		guard let username = username else { return nil }

		var periodParam: UserTopItemsParams.Period

		switch period {
		case .overall:
			periodParam = .overall
		case .week:
			periodParam = .last7Days
		case .month:
			periodParam = .last30days
		case .quarter:
			periodParam = .last90days
		case .halfYear:
			periodParam = .last180days
		case .year:
			periodParam = .lastYear
		}

		let topAlbumParams = UserTopItemsParams(
			user: username, period: periodParam, limit: UInt(limit))

		return (try? await lastFM?.User.getTopAlbums(params: topAlbumParams)).map { Array($0.items) } ?? []
	}

	// MARK: - Misc Functions

	func fetchArtworkURL(artist: String, track: String, album: String?) async -> URL? {
		// Try album artwork first if album is provided
		if let album = album, !album.isEmpty {
			let albumInfo = await fetchAlbumInfo(artist: artist, album: album)
			if let images = albumInfo?.image,
				let artwork = bestImageURL(images: images)
			{
				return artwork
			}
		}

		// Fallback to track artwork
		let trackInfo = await fetchTrackInfo(artist: artist, track: track)
		if let images = trackInfo?.album?.image,
			let artwork = bestImageURL(images: images)
		{
			return artwork
		}

		return nil
	}
}
