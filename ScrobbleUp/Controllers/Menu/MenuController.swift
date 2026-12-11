//
//  MenuController.swift
//  ScrobbleUp
//
//  Created by Liam Smith-Gales on 12/26/25.
//

import AppKit
import Combine
import LastFM
import SwiftUI

final class MenuController: NSObject, NSApplicationDelegate, NSWindowDelegate {

	private var statusItem: NSStatusItem?

	private let lastFm: LastFmManager = .shared
	private let listenBrainz: ListenBrainzManager = .shared

	// Menu components
	private let menu = NSMenu()
	private let menuBuilder: MenuBuilder
	private let recentTracksUpdater: RecentTracksUpdater
	private let topAlbumsUpdater: TopAlbumsUpdater
	private let userStatsUpdater: UserStatsUpdater
	private let menuActions: MenuActions

	private var recentTrackItems: [NSMenuItem] = []

	// Player style: a popover instead of the menu. Its rows are menu items that are never put
	// in a menu, so RecentTracksUpdater fills them the same way.
	private lazy var playerRecentItems = menuBuilder.createRecentTrackPlaceholders(
		count: 5, width: PlayerMenuView.width - 24)
	private let playerControls = PlayerControls()
	private lazy var playerStats = PlayerStats(updater: userStatsUpdater)
	private lazy var playerPopover: NSPopover = {
		let popover = NSPopover()
		popover.behavior = .transient
		// The player is drawn on the cover's colors, so its text stays light in Light Mode too.
		popover.appearance = NSAppearance(named: .darkAqua)
		let view = PlayerMenuView(
			context: WidgetContext(trackChangedDuration: 0),
			controls: playerControls,
			stats: playerStats,
			rows: playerRecentItems.compactMap(\.view),
			showMoreMenu: { [weak self] in self?.showPlayerMoreMenu() })
		let host = NSHostingController(rootView: view)
		host.sizingOptions = .preferredContentSize
		popover.contentViewController = host
		return popover
	}()
	private var menuBarStyle: MenuBarStyle { UserDefaults.standard.get(\.menuBarStyle) }

	// Last.fm views
	private var lastFmTopAlbumsGridView: TopAlbumsGridView?
	private var lastFmTopAlbumsHeaderView: MenuItemHeaderView?
	private var lastFmProfileMenuItem: NSMenuItem?
	private var lastFmScrobblesRowView: MenuItemStatsRowView?
	private var lastFmArtistsRowView: MenuItemStatsRowView?
	private var lastFmLovedTracksRowView: MenuItemStatsRowView?

	// ListenBrainz views
	private var listenBrainzTopAlbumsGridView: TopAlbumsGridView?
	private var listenBrainzTopAlbumsHeaderView: MenuItemHeaderView?
	private var listenBrainzProfileMenuItem: NSMenuItem?
	private var listenBrainzScrobblesRowView: MenuItemStatsRowView?
	private var listenBrainzLovedTracksRowView: MenuItemStatsRowView?

	private var periodMenuItems: [NSMenuItem] = []
	private var isMenuBuilt = false
	/// Which optional sections the menu was built with; a change means it needs rebuilding.
	private var builtLayout: MenuLayout?

	private struct MenuLayout: Equatable {
		let playerSelection: Bool
		let lastFm: Bool
		let listenBrainz: Bool
	}

	private var currentLayout: MenuLayout {
		MenuLayout(
			playerSelection: shouldShowPlayerSelection(),
			lastFm: lastFm.username != nil,
			listenBrainz: listenBrainz.username != nil)
	}

	private var contextObserver: NSObjectProtocol?
	private var favoriteStateObserver: NSObjectProtocol?
	private var lastFmPeriodObserver: AnyCancellable?
	private var listenBrainzPeriodObserver: AnyCancellable?
	private var showCurrentTrackObserver: AnyCancellable?
	private var showAlbumNameObserver: AnyCancellable?
	private var currentTrackObserver: AnyCancellable?
	private var menuBarStyleObserver: AnyCancellable?

	let core: CoreDataStack = .shared
	let appState: AppState = .shared

	override init() {
		self.menuBuilder = MenuBuilder()
		self.recentTracksUpdater = RecentTracksUpdater()
		self.topAlbumsUpdater = TopAlbumsUpdater()
		self.userStatsUpdater = UserStatsUpdater()
		self.menuActions = MenuActions()

		super.init()

		setupStatusBar()
		startObservingCoreDataChanges()
		startObservingPeriodChanges()
		startObservingStatusBarSettings()
		startObservingCurrentTrack()
		startObservingFavoriteStateChanges()
		menuBarStyleObserver = UserDefaults.standard.observe(\.menuBarStyle) { [weak self] _ in
			// The menu stays attached after its first open; the player needs clicks to reach it.
			self?.statusItem?.menu = nil
			self?.playerPopover.performClose(nil)
			self?.refreshRecentTracks()
		}
	}

	deinit {
		if let contextObserver {
			NotificationCenter.default.removeObserver(contextObserver)
		}
		if let favoriteStateObserver {
			NotificationCenter.default.removeObserver(favoriteStateObserver)
		}
		lastFmPeriodObserver?.cancel()
		listenBrainzPeriodObserver?.cancel()
		showCurrentTrackObserver?.cancel()
		showAlbumNameObserver?.cancel()
		currentTrackObserver?.cancel()
	}

	// MARK: - Status Bar

	private func setupStatusBar() {
		statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
		if let button = statusItem?.button {
			let config = NSImage.SymbolConfiguration(pointSize: 20, weight: .regular)
			let image = NSImage(named: "ScrobbleUp.menu")
			button.image = image?.withSymbolConfiguration(config)
			button.target = self
			button.action = #selector(showMenu)
		}
		updateStatusBarTitle()
	}

	private func updateStatusBarTitle() {
		guard let button = statusItem?.button else { return }

		let showTrack = UserDefaults.standard.get(\.showCurrentTrackInStatusBar)
		let showAlbum = UserDefaults.standard.get(\.showAlbumNameInStatusBar)

		if showTrack {
			let track = appState.currentTrack
			var components: [String] = []

			// Add title and artist
			if !track.title.isEmpty && track.title != "-" {
				components.append("\(track.title) - \(track.artist)")
			}

			// Add album if enabled and available
			if showAlbum, let album = track.album, !album.isEmpty {
				components.append("(\(album))")
			}

			if !components.isEmpty {
				button.title = " " + components.joined(separator: " ")
			} else {
				button.title = ""
			}
		} else {
			button.title = ""
		}
	}

	// MARK: - Core Data Observer

	private func startObservingCoreDataChanges() {
		let ctx = core.container.viewContext
		contextObserver = NotificationCenter.default.addObserver(
			forName: .NSManagedObjectContextObjectsDidChange,
			object: ctx,
			queue: .main
		) { [weak self] _ in
			// Only the local log changed; stats and top albums reload when the menu opens.
			self?.refreshRecentTracks()
		}
	}

	private func startObservingPeriodChanges() {
		lastFmPeriodObserver = UserDefaults.standard.observe(\.lastFmTopAlbumPeriod) {
			[weak self] _ in
			self?.refreshTopAlbums(for: .lastFm)
		}
		listenBrainzPeriodObserver = UserDefaults.standard.observe(\.listenBrainzTopAlbumPeriod) {
			[weak self] _ in
			self?.refreshTopAlbums(for: .listenBrainz)
		}
	}

	private func startObservingStatusBarSettings() {
		showCurrentTrackObserver = UserDefaults.standard.observe(\.showCurrentTrackInStatusBar) {
			[weak self] _ in
			self?.updateStatusBarTitle()
		}

		showAlbumNameObserver = UserDefaults.standard.observe(\.showAlbumNameInStatusBar) {
			[weak self] _ in
			self?.updateStatusBarTitle()
		}
	}

	private func startObservingCurrentTrack() {
		currentTrackObserver = appState.$currentTrack
			.sink { [weak self] _ in
				self?.updateStatusBarTitle()
			}
	}

	private func startObservingFavoriteStateChanges() {
		favoriteStateObserver = NotificationCenter.default.addObserver(
			forName: .currentTrackFavoriteStateChanged,
			object: nil,
			queue: .main
		) { [weak self] notification in
			self?.updateFirstRecentTrackFavoriteButton(notification: notification)
		}
	}

	private func updateFirstRecentTrackFavoriteButton(notification: Notification) {
		guard let userInfo = notification.userInfo,
			let isFavorited = userInfo["isFavorited"] as? Bool
		else { return }

		for row in [recentTrackItems.first, playerRecentItems.first] {
			guard
				let loveMenuItem = row?.submenu?.items.first(where: {
					$0.action == #selector(MenuActions.toggleTrackLove(_:))
				}),
				var payload = loveMenuItem.representedObject as? [String: Any],
				let artist = payload["artist"] as? String, let title = payload["title"] as? String,
				// Row 0 may still be the previous song until the playing one is logged; its
				// toggle reads this state, so only update it when it's the same track.
				artist.caseInsensitiveCompare(userInfo["artist"] as? String ?? "") == .orderedSame,
				title.caseInsensitiveCompare(userInfo["title"] as? String ?? "") == .orderedSame
			else { continue }

			loveMenuItem.title = isFavorited ? "Unfavorite Track" : "Favorite Track"
			loveMenuItem.image = NSImage(
				systemSymbolName: isFavorited ? "heart.fill" : "heart",
				accessibilityDescription: nil
			)?.configureForMenu(size: 16)
			payload["isFavorited"] = isFavorited
			loveMenuItem.representedObject = payload
		}
	}

	// MARK: - Menu Lifecycle

	func refresh() {
		refreshMenu()
	}

	@objc private func showMenu() {
		if menuBarStyle == .player { return togglePlayer() }
		buildMenuIfNeeded()
		refreshMenu()
		statusItem?.menu = menu
		statusItem?.button?.performClick(nil)
	}

	private func togglePlayer() {
		guard let button = statusItem?.button else { return }
		if playerPopover.isShown { return playerPopover.performClose(nil) }
		refreshRecentTracks()
		playerControls.refresh()
		playerStats.refresh()
		playerPopover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
		playerPopover.contentViewController?.view.window?.makeKey()
	}

	/// The "…" button: the playing track's menu, then the app items.
	private func showPlayerMoreMenu() {
		let track = appState.currentTrack
		let menu =
			track.title == "-"
			? NSMenu()
			: recentTracksUpdater.trackMenu(artist: track.artist, title: track.title, album: track.album)
		if !menu.items.isEmpty { menu.addItem(.separator()) }
		for (title, action) in [
			("Settings…", #selector(MenuActions.openSettings)),
			("About scrobble.up", #selector(MenuActions.openAbout)),
			("Quit scrobble.up", #selector(MenuActions.quitApp)),
		] {
			let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
			item.target = menuActions
			menu.addItem(item)
		}
		menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
	}

	private func buildMenuIfNeeded() {
		guard !isMenuBuilt else { return }
		buildMenu()
		isMenuBuilt = true
	}

	private func buildMenu() {
		menu.removeAllItems()
		menu.autoenablesItems = false
		builtLayout = currentLayout
		// Sections left out this time must not be refreshed through their old views.
		lastFmTopAlbumsGridView = nil
		lastFmTopAlbumsHeaderView = nil
		lastFmProfileMenuItem = nil
		lastFmScrobblesRowView = nil
		lastFmArtistsRowView = nil
		lastFmLovedTracksRowView = nil
		listenBrainzTopAlbumsGridView = nil
		listenBrainzTopAlbumsHeaderView = nil
		listenBrainzProfileMenuItem = nil
		listenBrainzScrobblesRowView = nil
		listenBrainzLovedTracksRowView = nil

		// Recently Played section
		let recentlyPlayedHeader = menuBuilder.createSectionHeader(title: "Recently Played")
		menu.addItem(recentlyPlayedHeader)

		recentTrackItems = menuBuilder.createRecentTrackPlaceholders(count: 5)
		recentTrackItems.forEach { menu.addItem($0) }

		menu.addItem(NSMenuItem.separator())

		// Player selection (if both players running)
		if shouldShowPlayerSelection() {
			let playerItems = menuBuilder.createPlayerSelectionSection(
				target: menuActions,
				action: #selector(MenuActions.handlePlayerOverrideSelection(_:))
			)
			playerItems.forEach { menu.addItem($0) }
			menu.addItem(NSMenuItem.separator())
		}

		// Last.fm section
		if lastFm.username != nil {
			let lastFmItem = menuBuilder.createScrobblerSection(
				for: .lastFm,
				target: menuActions,
				profileAction: #selector(MenuActions.openLastFmProfile)
			)
			menu.addItem(lastFmItem)

			// Store references to Last.fm views for updates
			extractViewReferences(from: lastFmItem, for: .lastFm)
		}

		// ListenBrainz section
		if listenBrainz.username != nil {
			let listenBrainzItem = menuBuilder.createScrobblerSection(
				for: .listenBrainz,
				target: menuActions,
				profileAction: #selector(MenuActions.openListenBrainzProfile)
			)
			menu.addItem(listenBrainzItem)

			// Store references to ListenBrainz views for updates
			extractViewReferences(from: listenBrainzItem, for: .listenBrainz)
		}

		menu.addItem(NSMenuItem.separator())

		let moreMenu = menuBuilder.createMoreSubmenu(
			target: menuActions, aboutAction: #selector(MenuActions.openAbout))
		let moreItem = NSMenuItem(title: "More", action: nil, keyEquivalent: "")
		moreItem.submenu = moreMenu
		menu.addItem(moreItem)

		let settingsItem = menuBuilder.createMenuItem(
			title: "Settings...",
			icon: "gear",
			keyEquivalent: ",",
			target: menuActions,
			action: #selector(MenuActions.openSettings)
		)
		menu.addItem(settingsItem)

		menu.addItem(NSMenuItem.separator())

		let quitItem = menuBuilder.createMenuItem(
			title: "Quit scrobble.up",
			icon: "xmark.rectangle",
			keyEquivalent: "q",
			target: menuActions,
			action: #selector(MenuActions.quitApp)
		)
		menu.addItem(quitItem)
	}

	private func extractViewReferences(from menuItem: NSMenuItem, for service: ScrobblerService) {
		guard let submenu = menuItem.submenu else { return }

		var statsRowIndex = 0

		for item in submenu.items {
			if let gridView = item.view as? TopAlbumsGridView {
				switch service {
				case .lastFm:
					lastFmTopAlbumsGridView = gridView
				case .listenBrainz:
					listenBrainzTopAlbumsGridView = gridView
				}
			} else if let headerView = item.view as? MenuItemHeaderView {
				switch service {
				case .lastFm:
					lastFmTopAlbumsHeaderView = headerView
				case .listenBrainz:
					listenBrainzTopAlbumsHeaderView = headerView
				}
			} else if let statsRow = item.view as? MenuItemStatsRowView {
				switch service {
				case .lastFm:
					if statsRowIndex == 0 {
						lastFmScrobblesRowView = statsRow
					} else if statsRowIndex == 1 {
						lastFmArtistsRowView = statsRow
					} else if statsRowIndex == 2 {
						lastFmLovedTracksRowView = statsRow
					}
				case .listenBrainz:
					if statsRowIndex == 0 {
						listenBrainzScrobblesRowView = statsRow
					} else if statsRowIndex == 1 {
						listenBrainzLovedTracksRowView = statsRow
					}
				}
				statsRowIndex += 1
			} else if item.action != nil && statsRowIndex == 0 {
				// This is the profile menu item (first actionable item)
				switch service {
				case .lastFm:
					lastFmProfileMenuItem = item
				case .listenBrainz:
					listenBrainzProfileMenuItem = item
				}
			}
		}
	}

	private func refreshMenu() {
		// Player switcher shown or hidden, or a service signed in or out since the last build.
		if currentLayout != builtLayout { buildMenu() }

		refreshRecentTracks()

		// Update player selection checkmarks
		if shouldShowPlayerSelection() {
			updatePlayerSelectionCheckmarks()
		}

		// Refresh Last.fm
		if lastFm.username != nil {
			refreshUserStats(for: .lastFm)
			refreshTopAlbums(for: .lastFm)
		}

		// Refresh ListenBrainz
		if listenBrainz.username != nil {
			refreshUserStats(for: .listenBrainz)
			refreshTopAlbums(for: .listenBrainz)
		}
	}

	private func refreshRecentTracks() {
		let recentEntries = LogEntry.fetchRecent(context: core.container.viewContext, limit: 10)
		let uniqueEntries = recentTracksUpdater.removeDuplicates(from: recentEntries)

		if menuBarStyle == .player {
			recentTracksUpdater.updateRecentTrackItems(
				playerRecentItems, with: Array(uniqueEntries.prefix(5)), inPlayer: true)
		} else {
			recentTracksUpdater.updateRecentTrackItems(
				recentTrackItems, with: Array(uniqueEntries.prefix(5)))
		}
	}

	private func refreshUserStats(for service: ScrobblerService) {
		switch service {
		case .lastFm:
			guard let profileItem = lastFmProfileMenuItem,
				let scrobblesRow = lastFmScrobblesRowView,
				let artistsRow = lastFmArtistsRowView,
				let lovedTracksRow = lastFmLovedTracksRowView
			else { return }

			userStatsUpdater.updateUserStats(
				profileItem: profileItem,
				scrobblesRow: scrobblesRow,
				artistsRow: artistsRow,
				lovedTracksRow: lovedTracksRow,
				service: .lastFm
			)

		case .listenBrainz:
			guard let profileItem = listenBrainzProfileMenuItem,
				let scrobblesRow = listenBrainzScrobblesRowView,
				let lovedTracksRow = listenBrainzLovedTracksRowView
			else { return }

			userStatsUpdater.updateUserStats(
				profileItem: profileItem,
				scrobblesRow: scrobblesRow,
				lovedTracksRow: lovedTracksRow,
				service: .listenBrainz
			)
		}
	}

	private func refreshTopAlbums(for service: ScrobblerService) {
		switch service {
		case .lastFm:
			guard let gridView = lastFmTopAlbumsGridView else { return }
			let period = UserDefaults.standard.get(\.lastFmTopAlbumPeriod)
			topAlbumsUpdater.updateTopAlbumsGrid(
				gridView,
				headerView: lastFmTopAlbumsHeaderView,
				period: period,
				service: .lastFm
			)

		case .listenBrainz:
			guard let gridView = listenBrainzTopAlbumsGridView else { return }
			let period = UserDefaults.standard.get(\.listenBrainzTopAlbumPeriod)
			topAlbumsUpdater.updateTopAlbumsGrid(
				gridView,
				headerView: listenBrainzTopAlbumsHeaderView,
				period: period,
				service: .listenBrainz
			)
		}
	}

	private func shouldShowPlayerSelection() -> Bool {
		let appleMusicRunning = !NSRunningApplication.runningApplications(
			withBundleIdentifier: "com.apple.Music"
		).isEmpty
		let spotifyRunning = !NSRunningApplication.runningApplications(
			withBundleIdentifier: "com.spotify.client"
		).isEmpty
		return appleMusicRunning && spotifyRunning
	}

	private func updatePlayerSelectionCheckmarks() {
		let playerOverride = UserDefaults.standard.get(\.playerOverride)
		let checkmark = menuBuilder.icons.checkmark

		for item in menu.items
		where item.action == #selector(MenuActions.handlePlayerOverrideSelection(_:)) {
			switch item.tag {
			case 0:
				item.image = playerOverride == .none ? checkmark : menuBuilder.icons.automatic
			case 1:
				item.image =
					playerOverride == .appleMusic ? checkmark : menuBuilder.icons.appleMusic
			case 2:
				item.image = playerOverride == .spotify ? checkmark : menuBuilder.icons.spotify
			default:
				break
			}
		}
	}
}
