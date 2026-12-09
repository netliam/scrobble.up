//
//  MotionArtworkService.swift
//  scrobble.up
//
//  Finds an album's moving cover (Apple Music "motion artwork"): a short looping HLS video.
//

import Foundation
import MusadoraKit
import MusicKit

/// The Apple Music API leaves `editorialVideo` out for third-party apps, so this finds the album in
/// the catalog and reads the video link from its public music.apple.com page.
/// shortcut: depends on that page's embedded JSON; if Apple changes it, lookups return nil and
/// widgets keep the still cover. Switch to the API if Apple ever exposes `editorialVideo`.
final class MotionArtworkService {
	static let shared = MotionArtworkService()

	/// Album pages are large; space them out.
	private let limiter = RateLimiter(minimumInterval: .seconds(1))
	private let session: URLSession
	/// nil values are cached too: most albums have no moving cover.
	private var cache: [String: URL?] = [:]
	private var inFlight: [String: Task<URL?, Error>] = [:]

	init(session: URLSession = .shared) {
		self.session = session
	}

	/// The album's square moving cover, or nil when it has none, it can't be found, or Apple Music
	/// access hasn't been granted (the catalog search needs it; this never asks).
	func videoURL(artist: String, album: String) async -> URL? {
		guard MusicAuthorization.currentStatus == .authorized else { return nil }
		let key = "\(artist)\u{1F}\(album)".lowercased()
		if let cached = cache[key] { return cached }

		let task = inFlight[key] ?? Task { try await lookUp(artist: artist, album: album) }
		inFlight[key] = task
		defer { inFlight[key] = nil }
		do {
			let url = try await task.value
			cache[key] = url
			return url
		} catch {
			// Not cached, so the next play of this album tries again.
			print("Motion artwork lookup failed for \(artist) – \(album): \(error)")
			return nil
		}
	}

	private func lookUp(artist: String, album: String) async throws -> URL? {
		let response = try await MCatalog.search(for: "\(album) \(artist)", types: [.albums], limit: 10)
		let candidates = Self.matches(
			Array(response.albums), album: album, artist: artist,
			title: \.title, artistName: \.artistName, isExplicit: { $0.contentRating == .explicit })
		// Editions of one album (clean, explicit, deluxe) don't all carry the video.
		for candidate in candidates.prefix(3) {
			guard let page = candidate.url else { continue }
			await limiter.waitIfNeeded()
			let (data, response) = try await session.data(from: page)
			guard (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
			if let video = Self.squareVideo(inAlbumPage: String(decoding: data, as: UTF8.self)) {
				return video
			}
		}
		return nil
	}

	/// Catalog results for this album by this artist: exact titles first, then titles that extend
	/// it (" - Single", " (Deluxe)"…), explicit editions first within each.
	static func matches<T>(
		_ items: [T], album: String, artist: String,
		title: (T) -> String, artistName: (T) -> String, isExplicit: (T) -> Bool
	) -> [T] {
		func fold(_ s: String) -> String {
			s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
				.trimmingCharacters(in: .whitespaces)
		}
		let album = fold(album)
		let artist = fold(artist)
		let ranked: [(rank: Int, item: T)] = items.compactMap { item in
			let itemArtist = fold(artistName(item))
			guard itemArtist == artist || itemArtist.contains(artist) || artist.contains(itemArtist)
			else { return nil }
			let itemTitle = fold(title(item))
			let titleRank: Int
			if itemTitle == album {
				titleRank = 0
			} else if itemTitle.hasPrefix(album) || album.hasPrefix(itemTitle) {
				titleRank = 2
			} else {
				return nil
			}
			return (titleRank + (isExplicit(item) ? 0 : 1), item)
		}
		return ranked.enumerated()
			.sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }
			.map(\.element.item)
	}

	/// The `motionDetailSquare` video link embedded in a music.apple.com album page.
	static func squareVideo(inAlbumPage html: String) -> URL? {
		guard let start = html.range(of: "\"motionDetailSquare\":") else { return nil }
		// The square entry is a previewFrame object followed by its "video"; stay within it.
		let entry = html[start.upperBound...].prefix(4000)
		guard let match = entry.firstMatch(of: #/"video":"(https:[^"]+?\.m3u8)"/#) else { return nil }
		return URL(string: String(match.1).replacingOccurrences(of: "\\/", with: "/"))
	}
}
