//
//  MusicBrainzService.swift
//  scrobble.up
//
//  Created by Liam Smith-Gales on 1/10/26.
//

import Foundation

/// Service for interacting with MusicBrainz API
actor MusicBrainzService {
	private let http: HTTPHelper
	private var mbidCache: [String: String] = [:]

	init(http: HTTPHelper) {
		self.http = http
	}

	// MARK: - MBID Lookup

	func lookupRecordingMBID(artist: String, track: String) async throws -> String? {
		let cacheKey = "\(artist.lowercased()):\(track.lowercased())"

		if let cachedMBID = mbidCache[cacheKey] {
			return cachedMBID
		}

		let cleanTrack = cleanSearchString(track)
		let cleanArtist = cleanSearchString(artist)

		if let mbid = try await searchMusicBrainz(
			query: "recording:\"\(cleanTrack)\" AND artist:\"\(cleanArtist)\""
		) {
			mbidCache[cacheKey] = mbid
			return mbid
		}

		// Try without quotes
		if let mbid = try await searchMusicBrainz(
			query: "recording:\(cleanTrack) AND artist:\(cleanArtist)"
		) {
			mbidCache[cacheKey] = mbid
			return mbid
		}

		// Try simple search
		if let mbid = try await searchMusicBrainz(
			query: "\(cleanTrack) \(cleanArtist)"
		) {
			mbidCache[cacheKey] = mbid
			return mbid
		}

		return nil
	}

	// MARK: - Recording Info

	func fetchRecordingReleases(mbid: String) async throws -> [[String: Any]]? {
		guard
			let recordingURL = URL(
				string: "https://musicbrainz.org/ws/2/recording/\(mbid)?inc=releases&fmt=json")
		else {
			return nil
		}

		do {
			let json = try await getJSON(recordingURL)
			return json["releases"] as? [[String: Any]]
		} catch {
			if case HTTPError.httpError(let statusCode, _) = error, statusCode != 503 {
				print("Error fetching recording info from MusicBrainz: \(error)")
			}
			return nil
		}
	}

	// MARK: - Album Search

	func searchRelease(artist: String, album: String) async throws -> String? {
		let query =
			"release:\"\(album)\" AND artist:\"\(artist)\""
			.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""

		guard
			let url = URL(
				string: "https://musicbrainz.org/ws/2/release?query=\(query)&limit=1&fmt=json")
		else {
			return nil
		}

		do {
			let json = try await getJSON(url)
			let releases = json["releases"] as? [[String: Any]]
			return releases?.first?["id"] as? String
		} catch {
			if case HTTPError.httpError(let statusCode, _) = error, statusCode != 503 {
				print("Error fetching album from MusicBrainz: \(error)")
			}
			return nil
		}
	}

	// MARK: - Artist Search

	func lookupArtistMBID(artist: String) async throws -> String? {
		let cacheKey = "artist:\(artist.lowercased())"
		if let cachedMBID = mbidCache[cacheKey] { return cachedMBID }

		let query =
			"artist:\"\(cleanSearchString(artist))\""
			.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
		guard
			let url = URL(
				string: "https://musicbrainz.org/ws/2/artist?query=\(query)&limit=10&fmt=json")
		else { return nil }

		let json = try await getJSON(url)
		let artists = json["artists"] as? [[String: Any]] ?? []
		// The top hit can be a near miss ("George Crumb" for "Crumb"); prefer an exact name.
		let exact = artists.first { Self.sameName($0["name"] as? String, artist) }
		let mbid = (exact ?? artists.first)?["id"] as? String
		if let mbid { mbidCache[cacheKey] = mbid }
		return mbid
	}

	static func sameName(_ found: String?, _ wanted: String) -> Bool {
		guard let found else { return false }
		return found.compare(
			wanted.trimmingCharacters(in: .whitespaces),
			options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
	}

	// MARK: - Private Helpers

	/// Every MusicBrainz request goes through here: it waits its turn in the 1 request/s
	/// queue and retries a 503 (MusicBrainz's "slow down") after backing off.
	private func getJSON(_ url: URL) async throws -> [String: Any] {
		var retries = 0
		while true {
			await RateLimiter.musicBrainz.waitIfNeeded()
			do {
				return try await http.getJSON(url: url, headers: nil)
			} catch HTTPError.httpError(statusCode: 503, _) where retries < 2 {
				retries += 1
				print("MusicBrainz busy (503), retrying in \(retries * 2)s")
				try await Task.sleep(for: .seconds(retries * 2))
			}
		}
	}

	private func searchMusicBrainz(query: String) async throws -> String? {
		print("MusicBrainz search: \(query)")

		// Errors propagate: a failed request must not look like "no such recording", or the
		// caller tries its next query straight away and the miss gets cached.
		let recordings = try await searchRecordings(query: query, limit: 5)
		guard !recordings.isEmpty
		else {
			print("   ℹ️ No results found")
			return nil
		}

		if let mbid = recordings.first?["id"] as? String {
			print("Found MBID: \(mbid)")
			if let title = recordings.first?["title"] as? String {
				print(" Recording title: \(title)")
			}
			return mbid
		}
		return nil
	}

	private func searchRecordings(query: String, limit: Int = 10) async throws -> [[String: Any]] {
		guard
			let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
			let url = URL(
				string:
					"https://musicbrainz.org/ws/2/recording?query=\(encodedQuery)&limit=\(limit)&fmt=json")
		else { return [] }
		return try await getJSON(url)["recordings"] as? [[String: Any]] ?? []
	}

	private func cleanSearchString(_ string: String) -> String {
		var cleaned = string

		// Remove featuring artists
		let featuringPatterns = ["(feat.", "(ft.", "feat.", "ft.", "featuring"]
		for pattern in featuringPatterns {
			if let range = cleaned.range(of: pattern, options: .caseInsensitive) {
				cleaned = String(cleaned[..<range.lowerBound])
			}
		}

		// Remove version suffixes
		let suffixPatterns = [
			"- Remaster", "- Remastered", "(Remaster)", "(Remastered)",
			"- Live", "(Live)", "- Explicit", "(Explicit)",
			"- Radio Edit", "(Radio Edit)", "- Single Version", "(Single Version)",
		]
		for pattern in suffixPatterns {
			if let range = cleaned.range(of: pattern, options: .caseInsensitive) {
				cleaned = String(cleaned[..<range.lowerBound])
			}
		}

		// Escape special characters
		let specialChars = [
			"\\", "+", "-", "&&", "||", "!", "(", ")", "{", "}", "[", "]",
			"^", "~", "*", "?", ":", "/",
		]
		for char in specialChars {
			cleaned = cleaned.replacingOccurrences(of: char, with: " ")
		}

		// Clean up whitespace
		cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
		cleaned = cleaned.replacingOccurrences(of: "  ", with: " ")

		return cleaned
	}
}
