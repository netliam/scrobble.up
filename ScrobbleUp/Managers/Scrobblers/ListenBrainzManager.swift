//
//  ListenBrainzManager.swift
//  scrobble.up
//
//  Created by Liam Smith-Gales on 12/31/25.
//

import Combine
import Foundation

@MainActor
/// A similar track from either Last.fm or ListenBrainz.
struct SimilarTrack: Codable {
	let title: String
	let artist: String
}

final class ListenBrainzManager: ObservableObject {

	// MARK: - Singleton

	static let shared = ListenBrainzManager()
	static let defaultBaseURL = "https://api.listenbrainz.org"

	// MARK: - Published Properties

	@Published private(set) var username: String?
	@Published private(set) var baseURL: String

	// MARK: - Services

	let authentication: ListenBrainzAuthService
	let scrobbling: ListenBrainzScrobblingService
	let feedback: ListenBrainzFeedbackService
	let stats: ListenBrainzStatsService
	let artwork: ListenBrainzArtworkService

	// MARK: - Private Properties

	private let config: ListenBrainzConfig

	private init() {
		self.config = ListenBrainzConfig.shared
		self.username = config.username
		self.baseURL = config.baseURL

		self.authentication = ListenBrainzAuthService(config: config)
		self.scrobbling = ListenBrainzScrobblingService(config: config)
		self.feedback = ListenBrainzFeedbackService(config: config)
		self.stats = ListenBrainzStatsService(config: config)
		self.artwork = ListenBrainzArtworkService(config: config)
	}

	// MARK: - Similar Artists

	/// The algorithm ListenBrainz uses on its own artist pages; the Labs API requires one.
	private static let similarArtistsAlgorithm =
		"session_based_days_7500_session_300_contribution_5_threshold_10_limit_100_filter_True_skip_30"

	/// Similar artist names from the ListenBrainz Labs API. Needs no account.
	func fetchSimilarArtists(artist: String, limit: Int) async -> [String]? {
		await similarArtists(of: artist)?.prefix(limit).map(\.name)
	}

	/// Similar artists, highest score first. nil means the lookup failed and may be retried;
	/// an unknown artist has none.
	private func similarArtists(of artist: String) async -> [(mbid: String, name: String)]? {
		let mbid: String
		do {
			guard let found = try await config.musicBrainz.lookupArtistMBID(artist: artist)
			else { return [] }
			mbid = found
		} catch {
			return nil
		}
		guard
			var components = URLComponents(
				string: "https://labs.api.listenbrainz.org/similar-artists/json")
		else { return nil }
		components.queryItems = [
			URLQueryItem(name: "artist_mbids", value: mbid),
			URLQueryItem(name: "algorithm", value: Self.similarArtistsAlgorithm),
		]
		guard let url = components.url,
			let data = try? await config.http.get(url: url),
			let results = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
		else { return nil }

		return results.compactMap { result in
			guard let mbid = result["artist_mbid"] as? String,
				let name = result["name"] as? String
			else { return nil }
			return (mbid, name)
		}
	}

	/// Each artist's most-played track, by artist MBID. Shared by every song from that artist.
	private var topTrackCache: [String: SimilarTrack?] = [:]

	/// The most-played track of each similar artist. ListenBrainz's per-track similarity data is
	/// too sparse to fill a menu, while its similar artists are good. The popularity endpoint
	/// needs a token, so this is empty when signed out.
	func fetchSimilarTracks(artist: String, track: String, limit: Int) async -> [SimilarTrack]? {
		guard let token = config.token else { return [] }
		guard let artists = await similarArtists(of: artist) else { return nil }

		var tracks: [SimilarTrack] = []
		for similar in artists.prefix(limit) {
			if let cached = topTrackCache[similar.mbid] {
				if let cached { tracks.append(cached) }
				continue
			}
			await RateLimiter.listenBrainz.waitIfNeeded()
			guard
				let url = URL(
					string: "\(config.baseURL)/1/popularity/top-recordings-for-artist/\(similar.mbid)"),
				let data = try? await config.http.get(
					url: url, headers: ["Authorization": "Token \(token)"]),
				let results = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
			else { return nil }

			// Results come sorted by listen count, highest first.
			let top = (results.first?["recording_name"] as? String).map {
				SimilarTrack(title: $0, artist: similar.name)
			}
			topTrackCache[similar.mbid] = top
			if let top { tracks.append(top) }
		}
		return tracks
	}

	// MARK: - Authentication

	func validateToken(_ token: String, baseURL: String? = nil) async throws -> String {
		let username = try await authentication.validateToken(token, baseURL: baseURL)
		self.username = config.username
		self.baseURL = config.baseURL
		return username
	}

	/// The user's profile page, on the custom server's web host when one is set.
	var profileURL: URL? {
		guard let username else { return nil }
		let web =
			baseURL.contains("api.listenbrainz.org")
			? "https://listenbrainz.org"
			: baseURL.replacingOccurrences(of: "/api", with: "").replacingOccurrences(of: "api.", with: "")
		return URL(string: "\(web)/user/\(username)")
	}

	func configure(token: String, username: String, baseURL: String? = nil) {
		authentication.configure(token: token, username: username, baseURL: baseURL)
		self.username = config.username
	}

	func signOut() {
		authentication.signOut()
		self.username = nil
		self.baseURL = Self.defaultBaseURL
	}
}
