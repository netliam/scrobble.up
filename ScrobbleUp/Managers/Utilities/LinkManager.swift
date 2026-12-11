//
//  LinkManager.swift
//  scrobble.up
//
//  Created by Liam Smith-Gales on 12/29/25.
//

import AppKit
import Foundation
import LastFM

final class LinkManager {
	static let shared = LinkManager()

	private let lastFm: LastFmManager = .shared

	private init() {}

	// MARK: - Public API

	func openArtist(artist: String) async {
		let preference = UserDefaults.standard.get(\.openLinksWith)

		guard let url = await resolveArtistURL(artist: artist, preference: preference) else {
			print("Failed to resolve artist URL")
			return
		}

		openURL(url, forPreference: preference)
	}

	func openTrack(artist: String, track: String, album: String? = nil) async {
		let preference = UserDefaults.standard.get(\.openLinksWith)

		guard
			let url = await resolveTrackURL(
				track: track,
				artist: artist,
				album: album,
				preference: preference
			)
		else {
			print("Failed to resolve track URL")
			return
		}

		openURL(url, forPreference: preference)
	}

	func openAlbum(artist: String, album: String) async {
		let preference = UserDefaults.standard.get(\.openLinksWith)

		guard let url = await resolveAlbumURL(artist: artist, album: album, preference: preference)
		else {
			print("Failed to resolve album URL")
			return
		}

		openURL(url, forPreference: preference)
	}

	/// A link to share: the same page "Open Track" goes to, as a web address.
	func trackURL(artist: String, track: String, album: String?) async -> URL? {
		let preference = UserDefaults.standard.get(\.openLinksWith)
		return Self.webURL(
			await resolveTrackURL(track: track, artist: artist, album: album, preference: preference))
	}

	func albumURL(artist: String, album: String) async -> URL? {
		let preference = UserDefaults.standard.get(\.openLinksWith)
		return Self.webURL(await resolveAlbumURL(artist: artist, album: album, preference: preference))
	}

	/// App links made shareable: music:// pages are the same pages on https, and Spotify's
	/// "spotify:search:…" links become the web player's search.
	static func webURL(_ url: URL?) -> URL? {
		guard let url else { return nil }
		if url.scheme == "music", var page = URLComponents(url: url, resolvingAgainstBaseURL: false) {
			page.scheme = "https"
			return page.url
		}
		guard url.scheme == "spotify" else { return url }
		let query = url.absoluteString.replacingOccurrences(of: "spotify:search:", with: "")
		return URL(string: "https://open.spotify.com/search/\(query)")
	}

	// MARK: - URL Resolution

	private func resolveArtistURL(artist: String, preference: OpenLinksWith) async -> URL? {
		switch preference {
		case .alwaysInLastFm:
			return await fetchArtistLinkLastFm(artist: artist)

		case .alwaysInAppleMusic:
			return await fetchArtistLinkMusic(artist: artist)

		case .alwaysInSpotify:
			return await fetchArtistLinkSpotify(artist: artist)
		}
	}

	private func resolveTrackURL(
		track: String,
		artist: String,
		album: String?,
		preference: OpenLinksWith
	) async -> URL? {
		switch preference {
		case .alwaysInLastFm:
			return await fetchTrackLinkLastFm(artist: artist, track: track)

		case .alwaysInAppleMusic:
			return await fetchTrackLinkMusic(artist: artist, track: track, album: album)

		case .alwaysInSpotify:
			return await fetchTrackLinkSpotify(artist: artist, title: track, album: album)
		}
	}

	private func resolveAlbumURL(artist: String, album: String, preference: OpenLinksWith) async
		-> URL?
	{
		switch preference {
		case .alwaysInLastFm:
			return await fetchAlbumLinkLastFm(artist: artist, album: album)

		case .alwaysInAppleMusic:
			return await fetchAlbumLinkMusic(artist: artist, album: album)

		case .alwaysInSpotify:
			return await fetchAlbumLinkSpotify(artist: artist, album: album)
		}
	}

	// MARK: - Open URL

	private func openURL(_ url: URL, forPreference preference: OpenLinksWith) {
		let appURL = applicationURL(for: url, preference: preference)

		let configuration = NSWorkspace.OpenConfiguration()
		configuration.activates = true

		if let appURL = appURL {
			NSWorkspace.shared.open(
				[url],
				withApplicationAt: appURL,
				configuration: configuration
			) { _, error in
				if let error = error {
					print("Failed to open link: \(error)")
				}
			}
		} else {
			NSWorkspace.shared.open(url)
		}
	}

	private func applicationURL(for url: URL, preference: OpenLinksWith) -> URL? {
		switch url.scheme {
		case "music":
			return URL(fileURLWithPath: "/System/Applications/Music.app")
		case "spotify":
			return NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client")
		default:
			switch preference {
			case .alwaysInAppleMusic:
				if url.host?.contains("apple.com") == true || url.host?.contains("itunes") == true {
					return URL(fileURLWithPath: "/System/Applications/Music.app")
				}
			case .alwaysInSpotify:
				if url.host?.contains("spotify.com") == true {
					return NSWorkspace.shared.urlForApplication(
						withBundleIdentifier: "com.spotify.client")
				}
			case .alwaysInLastFm:
				break
			}
			return nil
		}
	}

	// MARK: - Last.Fm Links

	private func fetchArtistLinkLastFm(artist: String) async -> URL? {
		if let url = await lastFm.fetchArtistInfo(artist: artist)?.url {
			return url
		}
		return nil
	}

	private func fetchTrackLinkLastFm(artist: String, track: String) async -> URL? {
		if let url = await lastFm.fetchTrackInfo(artist: artist, track: track)?.url {
			return url
		}

		return nil
	}

	private func fetchAlbumLinkLastFm(artist: String, album: String) async -> URL? {
		let albumInfo = await lastFm.fetchAlbumInfo(artist: artist, album: album)
		return albumInfo?.url
	}

	// MARK: - Apple Music Links

	private func fetchArtistLinkMusic(artist: String) async -> URL? {
		await musicLink(query: artist, entity: "allArtist", field: "artistLinkUrl")
	}

	private func fetchTrackLinkMusic(artist: String, track: String, album: String? = nil) async
		-> URL?
	{
		let query = [artist, track, album ?? ""].filter(\.isNotEmpty).joined(separator: " ")
		return await musicLink(query: query, entity: "song", field: "trackViewUrl")
	}

	private func fetchAlbumLinkMusic(artist: String, album: String) async -> URL? {
		await musicLink(query: "\(artist) \(album)", entity: "album", field: "collectionViewUrl")
	}

	/// The first search result's page, as a music:// link so it opens in the Music app. The
	/// search gives full store links (country, album and track ids), which Music opens reliably.
	private func musicLink(query: String, entity: String, field: String) async -> URL? {
		guard let searchURL = URLHelpers.makeITunesSearchURL(query: query, entity: entity),
			let json = await JSONHelpers.fetchJSON(from: searchURL),
			let page = ((json["results"] as? [[String: Any]])?.first?[field] as? String)
				.flatMap(URLComponents.init(string:))
		else { return nil }
		return Self.musicAppURL(page)
	}

	/// Drops iTunes' "uo" tracking parameter and swaps https for music://.
	static func musicAppURL(_ page: URLComponents) -> URL? {
		var page = page
		page.scheme = "music"
		page.queryItems = page.queryItems?.filter { $0.name != "uo" }
		if page.queryItems?.isEmpty == true { page.queryItems = nil }
		return page.url
	}

	// MARK: - Spotify Links

	private func fetchArtistLinkSpotify(artist: String) async -> URL? {
		let query = URLHelpers.encodeSearchQuery(artist)
		return URL(string: "spotify:search:\(query)")
	}

	private func fetchTrackLinkSpotify(artist: String, title: String, album: String? = nil) async
		-> URL?
	{
		var searchTerms = [artist, title]
		if let album = album {
			searchTerms.append(album)
		}
		let encoded = URLHelpers.encodeSearchQuery(searchTerms.joined(separator: " "))
		return URL(string: "spotify:search:\(encoded)")
	}

	private func fetchAlbumLinkSpotify(artist: String, album: String) async -> URL? {
		let query = URLHelpers.encodeSearchQuery(artist, album)
		return URL(string: "spotify:search:\(query)")
	}
}
