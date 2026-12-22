//
//  UserDefaultsKeys.swift
//  scrobble.up
//
//  Created by Liam Smith-Gales on 1/2/26.
//

import Foundation

enum Keys {
	static let hasCompletedOnboarding = UserDefaultsKey(
		"hasCompletedOnboarding", defaultValue: false)

	static let showIconInDock = UserDefaultsKey("showIconInDock", defaultValue: false)
	static let showArtworkInDock = UserDefaultsKey("showArtworkInDock", defaultValue: false)

	static let showDesktopWidget = UserDefaultsKey("showDesktopWidget", defaultValue: false)
	static let widgetWindowBehavior = UserDefaultsKey(
		"widgetWindowBehavior", defaultValue: WidgetWindowBehavior.desktop)
	/// A `WidgetLibrary.Entry` id: "builtin:<name>" or "user:<file name>".
	static let selectedWidget = UserDefaultsKey("selectedWidget", defaultValue: "builtin:Artwork")
	/// Lets `artwork` nodes with `"motion": true` play Apple Music's moving covers.
	static let motionArtwork = UserDefaultsKey("motionArtwork", defaultValue: true)

	static let showCurrentTrackInStatusBar = UserDefaultsKey(
		"showCurrentTrackInStatusBar", defaultValue: false)
	static let statusBarArtwork = UserDefaultsKey("statusBarArtwork", defaultValue: true)
	/// `{title}`, `{artist}` and `{album}` are replaced with the playing track's values.
	static let statusBarFormat = UserDefaultsKey("statusBarFormat", defaultValue: "{title} - {artist}")
	static let statusBarTitleStyle = UserDefaultsKey(
		"statusBarTitleStyle", defaultValue: StatusBarTextStyle(weight: .bold))
	static let statusBarArtistStyle = UserDefaultsKey(
		"statusBarArtistStyle", defaultValue: StatusBarTextStyle(weight: .medium))
	static let statusBarAlbumStyle = UserDefaultsKey(
		"statusBarAlbumStyle", defaultValue: StatusBarTextStyle())
	static let statusBarScrollText = UserDefaultsKey("statusBarScrollText", defaultValue: true)
	/// Points per second.
	static let statusBarScrollSpeed = UserDefaultsKey("statusBarScrollSpeed", defaultValue: 30)
	/// Points; longer text scrolls or is cut off with "…".
	static let statusBarMaxWidth = UserDefaultsKey("statusBarMaxWidth", defaultValue: 220)
	static let statusBarPlayPause = UserDefaultsKey("statusBarPlayPause", defaultValue: false)
	static let statusBarNext = UserDefaultsKey("statusBarNext", defaultValue: false)
	static let statusBarPrevious = UserDefaultsKey("statusBarPrevious", defaultValue: false)
	static let statusBarLove = UserDefaultsKey("statusBarLove", defaultValue: false)
	/// Clicking the track plays or pauses; right-click or Control-click opens the menu.
	static let statusBarClickToPlayPause = UserDefaultsKey(
		"statusBarClickToPlayPause", defaultValue: false)
	/// Comma-separated `StatusBarPart` raw values.
	static let statusBarOrder = UserDefaultsKey("statusBarOrder", defaultValue: "artwork,text,previous,playPause,next,love")

	static let showNotifications = UserDefaultsKey("showNotifications", defaultValue: true)
	static let updateNotifications = UserDefaultsKey("updateNotifications", defaultValue: true)
	static let ratingStatus = UserDefaultsKey("ratingStatus", defaultValue: true)
	static let infoCopied = UserDefaultsKey("infoCopied", defaultValue: true)
	static let playerChanged = UserDefaultsKey("playerChanged", defaultValue: true)

	static let playerSwitching = UserDefaultsKey(
		"playerSwitching", defaultValue: PlayerSwitching.automatic)
	static let playerOverride = UserDefaultsKey("playerOverride", defaultValue: PlayerOverride.none)
	static let trackFetchingMethod = UserDefaultsKey(
		"trackFetchingMethod", defaultValue: TrackFetchingMethod.mediaRemote)
	static let openLinksWith = UserDefaultsKey(
		"openLinksWith", defaultValue: OpenLinksWith.alwaysInAppleMusic)
	static let artworkSource = UserDefaultsKey("artworkSource", defaultValue: ArtworkSource.lastFm)
	static let similarSource = UserDefaultsKey("similarSource", defaultValue: SimilarSource.lastFm)
	static let showSimilar = UserDefaultsKey("showSimilar", defaultValue: true)
	static let menuBarStyle = UserDefaultsKey("menuBarStyle", defaultValue: MenuBarStyle.listenHistory)
	static let showPlayerStats = UserDefaultsKey("showPlayerStats", defaultValue: false)
	static let playerStatsService = UserDefaultsKey(
		"playerStatsService", defaultValue: ScrobblerService.lastFm)

	static let syncLikes = UserDefaultsKey("syncLikes", defaultValue: true)
	static let scrobbleTrackAt = UserDefaultsKey("scrobbleTrackAt", defaultValue: 50)

	static let listenBrainzEnabled = UserDefaultsKey("listenBrainzEnabled", defaultValue: true)
	static let listenBrainzBaseURL = UserDefaultsKey(
		"listenBrainzBaseURL", defaultValue: "https://api.listenbrainz.org")
	static let listenBrainzTopAlbumPeriod = UserDefaultsKey(
		"listenBrainzTopAlbumPeriod", defaultValue: TopAlbumPeriod.overall)

	static let lastFmEnabled = UserDefaultsKey("lastFmEnabled", defaultValue: true)
	static let lastFmTopAlbumPeriod = UserDefaultsKey(
		"lastFmTopAlbumPeriod", defaultValue: TopAlbumPeriod.overall)
}
