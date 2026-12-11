//
//  Utilities+CacheHelpers.swift
//  ScrobbleUp
//
//  Created by Liam Smith-Gales on 1/10/26.
//

import AppKit

enum CacheHelpers {

	static func makeCacheKey(artist: String, track: String, album: String? = nil) -> String {
		if let album = album, !album.isEmpty {
			return "\(artist)|\(track)|\(album)".lowercased()
		}
		return "\(artist)|\(track)".lowercased()
	}

	static func makeCacheKey(for entry: LogEntry) -> String {
		return makeCacheKey(artist: entry.artist, track: entry.title, album: entry.album)
	}
}
// MARK: - Image Helpers

enum ImageHelpers {

	static let menuArtworkSize = NSSize(width: 32, height: 32)
	static let menuArtworkCornerRadius: CGFloat = 4

	static func styleForMenu(_ image: NSImage) -> NSImage {
		return image.styled(size: menuArtworkSize, cornerRadius: menuArtworkCornerRadius)
	}
}

// MARK: - URL Helpers

enum URLHelpers {

	static func encodeSearchQuery(_ terms: String...) -> String {
		let combined = terms.joined(separator: " ")
		// .urlQueryAllowed keeps "&", "+" and "=", which would split "Simon & Garfunkel" into two parameters.
		let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?#"))
		return combined.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
	}

	/// Searches the user's own store, so links and availability match their Music app.
	static func makeITunesSearchURL(query: String, entity: String, limit: Int = 1) -> URL? {
		let encodedQuery = encodeSearchQuery(query)
		let country = Locale.current.region?.identifier ?? "US"
		return URL(
			string:
				"https://itunes.apple.com/search?term=\(encodedQuery)&entity=\(entity)&limit=\(limit)&country=\(country)"
		)
	}
}

// MARK: - JSON Helpers

enum JSONHelpers {

	static func fetchJSON(from url: URL, timeout: TimeInterval = 10) async -> [String: Any]? {
		do {
			var request = URLRequest(url: url)
			request.timeoutInterval = timeout
			let (data, _) = try await URLSession.shared.data(for: request)
			return try JSONSerialization.jsonObject(with: data) as? [String: Any]
		} catch {
			print("JSON fetch error from \(url): \(error)")
			return nil
		}
	}
}

// MARK: - String Helpers

extension String {
	var isNotEmpty: Bool {
		!isEmpty
	}
}
