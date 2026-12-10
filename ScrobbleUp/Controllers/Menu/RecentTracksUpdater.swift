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
	/// NSMenu holds its delegate weakly, so keep each submenu's loader alive here.
	private var submenuLoaders: [ObjectIdentifier: SubmenuLoader] = [:]
	private var lastDisplayedTracks: [String] = []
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

	func updateRecentTrackItems(_ items: [NSMenuItem], with entries: [LogEntry]) {
		DispatchQueue.main.async {
			let visibleEntries = Array(entries.prefix(items.count))
			let newTrackKeys = visibleEntries.map { CacheHelpers.makeCacheKey(for: $0) }

			// Update items with entries
			for (index, entry) in visibleEntries.enumerated() {
				let item = items[index]
				let cacheKey = newTrackKeys[index]
				let isNewTrack =
					index >= self.lastDisplayedTracks.count
					|| self.lastDisplayedTracks[index] != cacheKey

				self.configureTrackItem(item, with: entry)

				// Check if artwork is needed
				let needsArtwork = self.shouldFetchArtwork(for: entry, in: item)

				if isNewTrack || needsArtwork {
					self.loadArtwork(for: entry, into: item)
				}
				// Fetch similar content as the track joins the list, so opening its submenu
				// reads the cache instead of waiting on the network.
				if isNewTrack && self.showSimilar { self.prefetchSimilarContent(for: entry) }

				self.buildSubmenu(for: entry, item: item)
			}

			self.lastDisplayedTracks = newTrackKeys
			self.displayedItems = Array(items.prefix(visibleEntries.count))

			// Hide unused items
			items.dropFirst(entries.count).prefix(5 - entries.count).forEach {
				self.configureEmptyTrackItem($0)
			}
		}
	}

	private func shouldFetchArtwork(for entry: LogEntry, in item: NSMenuItem) -> Bool {
		guard item.view as? RecentlyPlayedMenuItemView != nil else { return true }
		return artworkManager.getCachedArtwork(
			artist: entry.artist,
			track: entry.title,
			album: entry.album
		) == nil
	}

	// MARK: - Item Configuration

    private func configureTrackItem(_ item: NSMenuItem, with entry: LogEntry) {
        item.target = nil
        item.action = nil
        item.representedObject = CacheHelpers.makeCacheKey(for: entry)
        item.isHidden = false
        item.isEnabled = true

        entry.cleanIfCorrupted()

        let artwork = getStyledArtwork(for: entry)
        let view = getOrCreateView(for: item)
        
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

	// MARK: - Track Details & Submenu

	/// Builds the row's submenu without any network requests; the favorite state and
	/// similar content (usually already cached by the prefetch) fill in when it first opens.
	private func buildSubmenu(for entry: LogEntry, item: NSMenuItem) {
		if let old = item.submenu { submenuLoaders[ObjectIdentifier(old)] = nil }

		let subMenu = NSMenu()
		subMenu.minimumWidth = 260

		addCopyMenuItem(to: subMenu, entry: entry)
		let loveItem = addLoveMenuItem(to: subMenu)

		guard showSimilar else {
			let loader = SubmenuLoader { [weak self] in
				self?.loadFavoriteState(into: loveItem, entry: entry)
			}
			submenuLoaders[ObjectIdentifier(subMenu)] = loader
			subMenu.delegate = loader
			item.submenu = subMenu
			return
		}

		subMenu.addItem(NSMenuItem.separator())

		let (artistsHeader, artistsLoading) = addSectionHeaders(
			to: subMenu, title: "Similar Artists")
		subMenu.addItem(NSMenuItem.separator())
		let (tracksHeader, tracksLoading) = addSectionHeaders(to: subMenu, title: "Similar Tracks")

		let loader = SubmenuLoader { [weak self] in
			guard let self else { return }
			self.loadFavoriteState(into: loveItem, entry: entry)
			self.loadSimilarContent(
				for: entry,
				subMenu: subMenu,
				artistsHeader: artistsHeader,
				artistsLoading: artistsLoading,
				tracksHeader: tracksHeader,
				tracksLoading: tracksLoading
			)
		}
		submenuLoaders[ObjectIdentifier(subMenu)] = loader
		subMenu.delegate = loader

		item.isEnabled = true
		item.submenu = subMenu
	}

	private func addCopyMenuItem(to menu: NSMenu, entry: LogEntry) {
		let copyItem = NSMenuItem(
			title: "Copy Artist & Title",
			action: #selector(MenuActions.copyArtistAndTitle(_:)),
			keyEquivalent: ""
		)
		copyItem.target = menuActions
		copyItem.representedObject = ["artist": entry.artist, "title": entry.title]
		menu.addItem(copyItem)
	}

	private func addLoveMenuItem(to menu: NSMenu) -> NSMenuItem {
		let loveItem = NSMenuItem(title: "Loading…", action: nil, keyEquivalent: "")
		loveItem.isEnabled = false
		menu.addItem(loveItem)
		return loveItem
	}

	private func loadFavoriteState(into loveItem: NSMenuItem, entry: LogEntry) {
		Task { [weak self] in
			guard let self else { return }
			let isFavorited = await playerManager.fetchFavoriteState(
				title: entry.title,
				artist: entry.artist
			)
			self.updateLoveMenuItem(loveItem, isFavorited: isFavorited, entry: entry)
		}
	}

	@MainActor
	private func updateLoveMenuItem(
		_ item: NSMenuItem, isFavorited: TrackFavoriteState, entry: LogEntry
	) {
		let isFavorite = isFavorited.isFavoritedOnAnyService
		item.title = isFavorite ? "Unfavorite Track" : "Favorite Track"
		item.action = #selector(MenuActions.toggleTrackLove(_:))
		item.target = menuActions
		// MenuActions.toggleTrackLove flips this row's own state, not the playing track's.
		item.representedObject = [
			"artist": entry.artist, "title": entry.title, "isFavorited": isFavorite,
		] as [String: Any]
		item.image = NSImage(
			systemSymbolName: isFavorite ? "heart.fill" : "heart",
			accessibilityDescription: nil
		)?.configureForMenu(size: 16)
		item.isEnabled = true
	}

	private func addSectionHeaders(to menu: NSMenu, title: String) -> (
		header: NSMenuItem, loading: NSMenuItem
	) {
		let header = NSMenuItem(title: title, action: nil, keyEquivalent: "")
		header.isEnabled = false
		menu.addItem(header)

		let loading = NSMenuItem(title: "Loading…", action: nil, keyEquivalent: "")
		loading.isEnabled = false
		menu.addItem(loading)

		return (header, loading)
	}

	private func loadSimilarContent(
		for entry: LogEntry,
		subMenu: NSMenu,
		artistsHeader: NSMenuItem,
		artistsLoading: NSMenuItem,
		tracksHeader: NSMenuItem,
		tracksLoading: NSMenuItem
	) {
		Task { [weak self] in
			guard let self = self else { return }

			async let artistsTask = self.similarArtistNames(for: entry.artist)
			async let tracksTask = self.similarTracks(artist: entry.artist, track: entry.title)

			let (similarArtists, similarTracks) = await (artistsTask, tracksTask)
            
			await MainActor.run {
				subMenu.removeItem(artistsLoading)
				subMenu.removeItem(tracksLoading)

				self.insertSimilarArtists(
					similarArtists ?? [],
					into: subMenu,
					after: artistsHeader,
					before: tracksHeader
				)

				self.insertSimilarTracks(
					similarTracks ?? [],
					into: subMenu,
					after: tracksHeader
				)
			}
		}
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

	private func insertSimilarArtists(
		_ artists: [String],
		into subMenu: NSMenu,
		after header: NSMenuItem,
		before tracksHeader: NSMenuItem
	) {
		guard let headerIndex = subMenu.items.firstIndex(of: header) else { return }

		// Clear previous items between header and tracksHeader
		clearMenuItems(in: subMenu, startingAt: headerIndex + 1, until: tracksHeader)

		let insertIndex = headerIndex + 1

		if artists.isEmpty {
			insertEmptyMessage("No similar artists", into: subMenu, at: insertIndex)
		} else {
			insertArtistMenuItems(artists, into: subMenu, startingAt: insertIndex)
		}
	}

	private func insertSimilarTracks(
		_ tracks: [SimilarTrack],
		into subMenu: NSMenu,
		after header: NSMenuItem
	) {
		guard let headerIndex = subMenu.items.firstIndex(of: header) else { return }

		// Clear previous items after header
		clearMenuItems(in: subMenu, startingAt: headerIndex + 1)

		let insertIndex = headerIndex + 1

		if tracks.isEmpty {
			insertEmptyMessage("No similar tracks", into: subMenu, at: insertIndex)
		} else {
			insertTrackMenuItems(tracks, into: subMenu, startingAt: insertIndex)
		}
	}

	/// Removes items from `startIndex` up to the next separator, or `stopItem` if it comes first.
	private func clearMenuItems(
		in menu: NSMenu, startingAt startIndex: Int, until stopItem: NSMenuItem? = nil
	) {
		while startIndex < menu.items.count,
			menu.items[startIndex] !== stopItem,
			!menu.items[startIndex].isSeparatorItem
		{
			menu.removeItem(at: startIndex)
		}
	}

	private func insertEmptyMessage(_ message: String, into menu: NSMenu, at index: Int) {
		let item = NSMenuItem(title: message, action: nil, keyEquivalent: "")
		item.isEnabled = false
		menu.insertItem(item, at: index)
	}

	private func insertArtistMenuItems(
		_ artists: [String], into menu: NSMenu, startingAt startIndex: Int
	) {
		var insertIndex = startIndex
		for artist in artists {
			let menuItem = NSMenuItem(
				title: artist,
				action: #selector(MenuActions.openArtistPage(_:)),
				keyEquivalent: ""
			)
			menuItem.target = menuActions
			menuItem.representedObject = ["artist": artist]
			menuItem.isEnabled = true
			menuItem.truncateTitle(maxWidth: 200)
			menu.insertItem(menuItem, at: insertIndex)
			insertIndex += 1
		}
	}

	private func insertTrackMenuItems(
		_ tracks: [SimilarTrack], into menu: NSMenu, startingAt startIndex: Int
	) {
		var insertIndex = startIndex
		for track in tracks {
			let menuItem = NSMenuItem(
				title: track.title,
				action: #selector(MenuActions.openTrackPage(_:)),
				keyEquivalent: ""
			)
			menuItem.target = menuActions
			menuItem.representedObject = [
				"artist": track.artist,
				"title": track.title,
			]
			menuItem.isEnabled = true

			let view = RecentlyPlayedMenuItemView(width: 260)
			view.configure(title: track.title, subtitle: track.artist, image: nil)
			menuItem.view = view

			menu.insertItem(menuItem, at: insertIndex)
			insertIndex += 1
		}
	}
}

/// Runs `onFirstOpen` the first time its submenu opens, so a row's favorite state is only
/// looked up when someone hovers it.
final class SubmenuLoader: NSObject, NSMenuDelegate {
	private var onFirstOpen: (() -> Void)?

	init(onFirstOpen: @escaping () -> Void) {
		self.onFirstOpen = onFirstOpen
	}

	func menuWillOpen(_ menu: NSMenu) {
		onFirstOpen?()
		onFirstOpen = nil
	}
}
