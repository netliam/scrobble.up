//
//  RecentTracksUpdater.swift
//  ScrobbleUp
//
//  Created by Liam Smith-Gales on 1/5/26.
//

import AppKit
import LastFM

final class RecentTracksUpdater {

	// MARK: - Dependencies

	private let lastFm: LastFmManager = .shared
	private let artworkManager: ArtworkManager = .shared
	private let playerManager: PlayerManager = .shared
	private let menuActions = MenuActions()

	// MARK: - Cache

	/// Similar artists/tracks barely change, so keep them for a week, across launches.
	/// The file names are versioned: bump them when a lookup fix makes old results wrong.
	private static let similarCacheLifetime: TimeInterval = 7 * 24 * 60 * 60
	private let similarArtistsCache = ExpiringDiskCache<[String]>(
		name: "SimilarArtists-v2", lifetime: similarCacheLifetime)
	private let similarTracksCache = ExpiringDiskCache<[SimilarTrack]>(
		name: "SimilarTracks-v3", lifetime: similarCacheLifetime)
	/// Lookups still queued or running, so rows by the same artist share one request.
	private var similarArtistsInFlight: [String: Task<[String]?, Never>] = [:]
	private var similarTracksInFlight: [String: Task<[SimilarTrack]?, Never>] = [:]
	private var displayedItems: [NSMenuItem] = []
	private var artworkObserver: NSObjectProtocol?

	init() {
		// Covers often arrive after the row was drawn (from MediaRemote or an online lookup).
		artworkObserver = NotificationCenter.default.addObserver(
			forName: .artworkCached, object: nil, queue: .main
		) { [weak self] note in
			guard let key = note.object as? String else { return }
			MainActor.assumeIsolated { self?.applyCachedArtwork(forKey: key) }
		}
	}

	deinit {
		if let artworkObserver { NotificationCenter.default.removeObserver(artworkObserver) }
	}

	@MainActor
	private func applyCachedArtwork(forKey key: String) {
		for item in displayedItems where item.representedObject as? String == key {
			guard let view = item.view as? RecentlyPlayedMenuItemView,
				let artwork = artworkManager.getCachedArtwork(forKey: key)
			else { continue }
			view.image = ImageHelpers.styleForMenu(artwork)
		}
	}

	// MARK: - Public API

    func removeDuplicates(from entries: [LogEntry]) -> [LogEntry] {
        var seen = Set<String>()
        return entries.filter { entry in
            guard entry.isValid else {
                print("Filtering out invalid LogEntry: '\(entry.title)' by '\(entry.artist)'")
                return false
            }
            
            let key = CacheHelpers.makeCacheKey(for: entry)
            if seen.contains(key) {
                return false
            } else {
                seen.insert(key)
                return true
            }
        }
    }

	/// Fills `items` with `entries`. `inPlayer` rows also show when they played and an unsent
	/// mark, and open their track menu on right-click instead of as a submenu.
	func updateRecentTrackItems(
		_ items: [NSMenuItem], with entries: [LogEntry], inPlayer: Bool = false
	) {
		DispatchQueue.main.async {
			let visibleEntries = Array(entries.prefix(items.count))
			let newTrackKeys = visibleEntries.map { CacheHelpers.makeCacheKey(for: $0) }

			for (index, entry) in visibleEntries.enumerated() {
				let item = items[index]
				let cacheKey = newTrackKeys[index]
				// Each row knows what it shows; the menu and the player have separate rows.
				let isNewTrack = item.representedObject as? String != cacheKey

				self.configureTrackItem(item, with: entry, readArtwork: isNewTrack)

				let needsArtwork = self.shouldFetchArtwork(for: entry, in: item)

				if isNewTrack || needsArtwork {
					self.loadArtwork(for: entry, into: item)
				}
				// Fetch similar content as the track joins the list, so opening its submenu
				// reads the cache instead of waiting on the network.
				if isNewTrack && self.showSimilar { self.prefetchSimilarContent(for: entry) }

				self.buildSubmenu(for: entry, item: item)
				if inPlayer, let view = item.view as? RecentlyPlayedMenuItemView {
					view.detail = Self.timeAgo(entry.date)
					view.marksUnscrobbled = true
					view.menu = item.submenu
				}
			}

			self.displayedItems = Array(items.prefix(visibleEntries.count))

			items.dropFirst(entries.count).prefix(5 - entries.count).forEach {
				self.configureEmptyTrackItem($0)
			}
		}
	}

	/// "now", "13m", "5h", "3d".
	static func timeAgo(_ date: Date, now: Date = Date()) -> String {
		let minutes = Int(now.timeIntervalSince(date) / 60)
		switch minutes {
		case ..<1: return "now"
		case ..<60: return "\(minutes)m"
		case ..<(24 * 60): return "\(minutes / 60)h"
		default: return "\(minutes / (24 * 60))d"
		}
	}

	private func shouldFetchArtwork(for entry: LogEntry, in item: NSMenuItem) -> Bool {
		guard item.view as? RecentlyPlayedMenuItemView != nil else { return true }
		return !artworkManager.hasCachedArtwork(
			artist: entry.artist, track: entry.title, album: entry.album)
	}

	// MARK: - Item Configuration

    /// `readArtwork` reads the cover from disk; otherwise the row keeps the thumbnail it has.
    private func configureTrackItem(_ item: NSMenuItem, with entry: LogEntry, readArtwork: Bool) {
        item.target = nil
        item.action = nil
        item.representedObject = CacheHelpers.makeCacheKey(for: entry)
        item.isHidden = false
        item.view?.isHidden = false
        item.isEnabled = true

        entry.cleanIfCorrupted()

        let view = getOrCreateView(for: item)
        let artwork = readArtwork || view.image == nil ? getStyledArtwork(for: entry) : view.image

        view.configure(
            title: entry.displayTitle,
            subtitle: entry.displayArtist,
            image: artwork,
            isScrobbled: entry.scrobbled
        )
    }

	private func getStyledArtwork(for entry: LogEntry) -> NSImage {
		let cachedArtwork =
			artworkManager.getCachedArtwork(
				artist: entry.artist,
				track: entry.title,
				album: entry.album
			) ?? artworkManager.placeholder()

		return ImageHelpers.styleForMenu(cachedArtwork)
	}

	private func getOrCreateView(for item: NSMenuItem) -> RecentlyPlayedMenuItemView {
		if let existingView = item.view as? RecentlyPlayedMenuItemView {
			return existingView
		}
		let view = RecentlyPlayedMenuItemView(width: 260)
		item.view = view
		return view
	}

	private func configureEmptyTrackItem(_ item: NSMenuItem) {
		if let view = item.view as? RecentlyPlayedMenuItemView {
			view.configure(title: "—", subtitle: nil, image: nil)
		}
		item.representedObject = nil
		item.isHidden = true
		item.view?.isHidden = true  // the player shows the views outside a menu
		item.isEnabled = false
	}

	// MARK: - Artwork Loading

	private func loadArtwork(for entry: LogEntry, into item: NSMenuItem) {
		// The playing track gets its cover from the player; the menu picks it up from the cache.
		if isCurrentTrack(entry) { return }
		Task {
			if let artwork = await artworkManager.fetchArtwork(
				artist: entry.artist,
				track: entry.title,
				album: entry.album
			) {
				updateItemArtwork(item, with: artwork, for: entry)
			}
		}
	}

	private func isCurrentTrack(_ entry: LogEntry) -> Bool {
		let current = AppState.shared.currentTrack
		return CacheHelpers.makeCacheKey(for: entry)
			== CacheHelpers.makeCacheKey(
				artist: current.artist.trimmingCharacters(in: .whitespaces),
				track: current.title.trimmingCharacters(in: .whitespaces),
				album: current.album?.trimmingCharacters(in: .whitespaces))
	}

	@MainActor
	private func updateItemArtwork(_ item: NSMenuItem, with artwork: NSImage, for entry: LogEntry) {
		guard verifyItemMatchesEntry(item, entry: entry),
			let view = item.view as? RecentlyPlayedMenuItemView
		else { return }
		view.image = ImageHelpers.styleForMenu(artwork)
	}

	private func verifyItemMatchesEntry(_ item: NSMenuItem, entry: LogEntry) -> Bool {
		let currentKey = item.representedObject as? String
		let entryKey = CacheHelpers.makeCacheKey(for: entry)
		return currentKey == entryKey
	}

	// MARK: - Track Menu

	/// The row's menu: its submenu in the listen-history menu, its right-click menu in the
	/// player. Built without network requests; the favorite state and similar content
	/// (usually already cached by the prefetch) fill in when it first opens.
	private func buildSubmenu(for entry: LogEntry, item: NSMenuItem) {
		item.submenu = trackMenu(artist: entry.artist, title: entry.title, album: entry.album)
		item.isEnabled = true
	}

	func trackMenu(artist: String, title: String, album: String?) -> NSMenu {
		let menu = NSMenu()
		menu.minimumWidth = 220
		menu.autoenablesItems = false
		let payload = ["artist": artist, "title": title, "album": album ?? ""]

		func add(_ title: String, _ action: Selector) {
			let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
			item.target = menuActions
			item.representedObject = payload
			menu.addItem(item)
		}

		add("Copy Track Info", #selector(MenuActions.copyArtistAndTitle(_:)))
		add("Copy Link", #selector(MenuActions.copyTrackLink(_:)))
		if let album, !album.isEmpty {
			add("Copy Album Link", #selector(MenuActions.copyAlbumLink(_:)))
		}
		let loveItem = NSMenuItem(title: "Loading…", action: nil, keyEquivalent: "")
		loveItem.isEnabled = false
		menu.addItem(loveItem)

		menu.addItem(.separator())
		add("Open Artist", #selector(MenuActions.openArtistPage(_:)))
		add("Open Track", #selector(MenuActions.openTrackPage(_:)))

		if showSimilar {
			menu.addItem(.separator())
			menu.addItem(
				similarItem("Similar Artists") { [weak self] in
					guard let self else { return [] }
					let names = await self.similarArtistNames(for: artist) ?? []
					return names.isEmpty
						? [Self.emptyItem("No similar artists")]
						: names.map(self.artistMenuItem)
				})
			menu.addItem(
				similarItem("Similar Tracks") { [weak self] in
					guard let self else { return [] }
					let tracks = await self.similarTracks(artist: artist, track: title) ?? []
					return tracks.isEmpty
						? [Self.emptyItem("No similar tracks")] : tracks.map(self.trackMenuItem)
				})
		}

		SubmenuLoader.attach(to: menu) { [weak self] in
			self?.loadFavoriteState(into: loveItem, artist: artist, title: title)
		}
		return menu
	}

	/// A "Loading…" submenu that fills in from `load` the first time it opens.
	private func similarItem(
		_ title: String, load: @escaping @MainActor () async -> [NSMenuItem]
	) -> NSMenuItem {
		let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
		let submenu = NSMenu()
		submenu.addItem(Self.emptyItem("Loading…"))
		SubmenuLoader.attach(to: submenu) {
			Task { @MainActor in
				let items = await load()
				submenu.removeAllItems()
				items.forEach(submenu.addItem)
			}
		}
		item.submenu = submenu
		return item
	}

	private static func emptyItem(_ title: String) -> NSMenuItem {
		let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
		item.isEnabled = false
		return item
	}

	private func loadFavoriteState(into loveItem: NSMenuItem, artist: String, title: String) {
		Task { [weak self] in
			guard let self else { return }
			let state = await playerManager.fetchFavoriteState(title: title, artist: artist)
			self.updateLoveMenuItem(loveItem, isFavorited: state, artist: artist, title: title)
		}
	}

	@MainActor
	private func updateLoveMenuItem(
		_ item: NSMenuItem, isFavorited: TrackFavoriteState, artist: String, title: String
	) {
		let isFavorite = isFavorited.isFavoritedOnAnyService
		item.title = isFavorite ? "Unfavorite Track" : "Favorite Track"
		item.action = #selector(MenuActions.toggleTrackLove(_:))
		item.target = menuActions
		// MenuActions.toggleTrackLove flips this row's own state, not the playing track's.
		item.representedObject = [
			"artist": artist, "title": title, "isFavorited": isFavorite,
		] as [String: Any]
		item.image = NSImage(
			systemSymbolName: isFavorite ? "heart.fill" : "heart",
			accessibilityDescription: nil
		)?.configureForMenu(size: 16)
		item.isEnabled = true
	}


	/// The Settings switch for the Similar Artists and Similar Tracks sections.
	private var showSimilar: Bool { UserDefaults.standard.get(\.showSimilar) }

	private func prefetchSimilarContent(for entry: LogEntry) {
		Task { [weak self] in
			guard let self else { return }
			async let artists = self.similarArtistNames(for: entry.artist)
			async let tracks = self.similarTracks(artist: entry.artist, track: entry.title)
			_ = await (artists, tracks)
		}
	}

	/// The source picked in Settings; Last.fm needs the user's own API key, so without one
	/// this falls back to ListenBrainz.
	private var similarSource: SimilarSource {
		lastFm.apiKey == nil ? .listenBrainz : UserDefaults.standard.get(\.similarSource)
	}

	private func similarArtistNames(for artist: String) async -> [String]? {
		let source = similarSource
		// Keyed by source so switching it in Settings doesn't show the other source's results.
		let key = "\(source.rawValue):\(artist.lowercased())"
		if let cached = similarArtistsCache[key] { return cached }
		if let pending = similarArtistsInFlight[key] { return await pending.value }

		let task = Task { await self.fetchSimilarArtistNames(for: artist, from: source) }
		similarArtistsInFlight[key] = task
		let names = await task.value
		similarArtistsInFlight[key] = nil
		// Failures aren't cached, so the next refresh retries.
		if let names { similarArtistsCache.set(names, for: key) }
		return names
	}

	private func fetchSimilarArtistNames(
		for artist: String, from source: SimilarSource
	) async -> [String]? {
		switch source {
		case .lastFm:
			await RateLimiter.lastFm.waitIfNeeded()
			return await lastFm.fetchSimilarArtists(artist: artist, autocorrect: true, limit: 7)?
				.map(\.name)
		case .listenBrainz:
			await RateLimiter.listenBrainz.waitIfNeeded()
			return await ListenBrainzManager.shared.fetchSimilarArtists(artist: artist, limit: 7)
		}
	}

	private func similarTracks(artist: String, track: String) async -> [SimilarTrack]? {
		let source = similarSource
		let key = "\(source.rawValue):" + CacheHelpers.makeCacheKey(artist: artist, track: track)
		if let cached = similarTracksCache[key] { return cached }
		if let pending = similarTracksInFlight[key] { return await pending.value }

		let task = Task { await self.fetchSimilarTracks(artist: artist, track: track, from: source) }
		similarTracksInFlight[key] = task
		let tracks = await task.value
		similarTracksInFlight[key] = nil
		if let tracks { similarTracksCache.set(tracks, for: key) }
		return tracks
	}

	private func fetchSimilarTracks(
		artist: String, track: String, from source: SimilarSource
	) async -> [SimilarTrack]? {
		switch source {
		case .lastFm:
			await RateLimiter.lastFm.waitIfNeeded()
			return await lastFm.fetchSimilarTracks(
				artist: artist, track: track, autocorrect: true, limit: 7)?
				.map { SimilarTrack(title: $0.name, artist: $0.artist.name) }
		case .listenBrainz:
			await RateLimiter.listenBrainz.waitIfNeeded()
			return await ListenBrainzManager.shared.fetchSimilarTracks(
				artist: artist, track: track, limit: 7)
		}
	}

	private func artistMenuItem(_ artist: String) -> NSMenuItem {
		let item = NSMenuItem(
			title: artist, action: #selector(MenuActions.openArtistPage(_:)), keyEquivalent: "")
		item.target = menuActions
		item.representedObject = ["artist": artist]
		item.truncateTitle(maxWidth: 200)
		return item
	}

	private func trackMenuItem(_ track: SimilarTrack) -> NSMenuItem {
		let item = NSMenuItem(
			title: track.title, action: #selector(MenuActions.openTrackPage(_:)), keyEquivalent: "")
		item.target = menuActions
		item.representedObject = ["artist": track.artist, "title": track.title]
		let view = RecentlyPlayedMenuItemView(width: 260)
		view.configure(title: track.title, subtitle: track.artist, image: nil)
		item.view = view
		return item
	}
}


/// Runs `onFirstOpen` the first time its submenu opens, so a row's favorite state is only
/// looked up when someone opens it.
final class SubmenuLoader: NSObject, NSMenuDelegate {
	private var onFirstOpen: (() -> Void)?

	init(onFirstOpen: @escaping () -> Void) {
		self.onFirstOpen = onFirstOpen
	}

	nonisolated(unsafe) private static var associationKey: UInt8 = 0

	/// NSMenu holds its delegate weakly, so the menu keeps its loader alive itself.
	static func attach(to menu: NSMenu, onFirstOpen: @escaping () -> Void) {
		let loader = SubmenuLoader(onFirstOpen: onFirstOpen)
		menu.delegate = loader
		objc_setAssociatedObject(menu, &associationKey, loader, .OBJC_ASSOCIATION_RETAIN)
	}

	func menuWillOpen(_ menu: NSMenu) {
		onFirstOpen?()
		onFirstOpen = nil
	}
}
