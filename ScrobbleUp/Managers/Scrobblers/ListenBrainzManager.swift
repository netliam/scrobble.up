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
		// nil means the lookup failed and may be retried; an unknown artist has no similar artists.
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

		// Results come sorted by score, highest first.
		return Array(results.compactMap { $0["name"] as? String }.prefix(limit))
	}

	/// The Labs API's similar-recordings endpoint only accepts its own algorithm names.
	private static let similarTracksAlgorithm =
		"session_based_days_9000_session_300_contribution_5_threshold_15_limit_50_skip_30"

	/// Similar tracks from the ListenBrainz Labs API. Needs no account.
	func fetchSimilarTracks(artist: String, track: String, limit: Int) async -> [SimilarTrack]? {
		// nil means the lookup failed and may be retried; an unknown recording has no similar tracks.
		let mbid: String
		do {
			guard
				let found = try await config.musicBrainz.lookupRecordingMBID(
					artist: artist, track: track)
			else { return [] }
			mbid = found
		} catch {
			return nil
		}
		guard
			var components = URLComponents(
				string: "https://labs.api.listenbrainz.org/similar-recordings/json")
		else { return nil }
		components.queryItems = [
			URLQueryItem(name: "recording_mbids", value: mbid),
			URLQueryItem(name: "algorithm", value: Self.similarTracksAlgorithm),
		]
		guard let url = components.url,
			let data = try? await config.http.get(url: url),
			let results = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
		else { return nil }

		// Results come sorted by score, highest first.
		let tracks = results.compactMap { result -> SimilarTrack? in
			guard let title = result["recording_name"] as? String,
				let artist = result["artist_credit_name"] as? String
			else { return nil }
			return SimilarTrack(title: title, artist: artist)
		}
		return Array(tracks.prefix(limit))
	}

	// MARK: - Authentication

	func validateToken(_ token: String, baseURL: String? = nil) async throws -> String {
		let username = try await authentication.validateToken(token, baseURL: baseURL)
		self.username = config.username
		self.baseURL = config.baseURL
		return username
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
