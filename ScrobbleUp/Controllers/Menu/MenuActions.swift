//
//  MenuActions.swift
//  scrobble.up
//
//  Created by Liam Smith-Gales on 1/5/26.
//

import AppKit

final class MenuActions: NSObject {

	// MARK: - Dependencies

	private let appState: AppState = .shared
	private let notifications: NotificationsController = .shared
	private let playerManager: PlayerManager = .shared

	// MARK: - App Actions

	@objc func quitApp() {
		NSApp.terminate(nil)
	}

	@objc func openSettings() {
		appState.openSettings()
	}

	@objc func openAbout() {
		AppDelegate.shared?.showAboutWindow()
	}

	// MARK: - Player Selection

	@objc func handlePlayerOverrideSelection(_ sender: NSMenuItem) {
		// The checkmark moves on the next open: MenuController.refreshMenu redraws it.
		switch sender.tag {
		case 0: UserDefaults.standard.set(.none, for: \.playerOverride)
		case 1: UserDefaults.standard.set(.appleMusic, for: \.playerOverride)
		case 2: UserDefaults.standard.set(.spotify, for: \.playerOverride)
		default: break
		}
	}

	// MARK: - Track Actions

	@objc func copyArtistAndTitle(_ sender: NSMenuItem) {
		guard let payload = sender.representedObject as? [String: String],
			let artist = payload["artist"],
			let title = payload["title"]
		else { return }

		let text = "\(artist) — \(title)"
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(text, forType: .string)
		notifications.infoCopied()
	}

	@objc func copyTrackLink(_ sender: NSMenuItem) {
		guard let payload = sender.representedObject as? [String: String],
			let artist = payload["artist"], let title = payload["title"]
		else { return }
		let album = payload["album"].flatMap { $0.isEmpty ? nil : $0 }
		Task {
			copy(await LinkManager.shared.trackURL(artist: artist, track: title, album: album), "Copied Link")
		}
	}

	@objc func copyAlbumLink(_ sender: NSMenuItem) {
		guard let payload = sender.representedObject as? [String: String],
			let artist = payload["artist"], let album = payload["album"], !album.isEmpty
		else { return }
		Task { copy(await LinkManager.shared.albumURL(artist: artist, album: album), "Copied Album Link") }
	}

	@MainActor
	private func copy(_ url: URL?, _ message: String) {
		guard let url else { return NSSound.beep() }
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(url.absoluteString, forType: .string)
		notifications.infoCopied(message)
	}

	@objc func toggleTrackLove(_ sender: NSMenuItem) {
		guard var payload = sender.representedObject as? [String: Any],
			let artist = payload["artist"] as? String,
			let title = payload["title"] as? String
		else { return }
		let target = !(payload["isFavorited"] as? Bool ?? false)

		Task {
			await playerManager.setFavoriteState(favorited: target, title: title, artist: artist)

			sender.title = target ? "Unfavorite Track" : "Favorite Track"
			sender.image = NSImage(
				systemSymbolName: target ? "heart.fill" : "heart",
				accessibilityDescription: nil
			)?.configureForMenu(size: 16)
			payload["isFavorited"] = target
			sender.representedObject = payload
		}
	}

	@objc func openArtistPage(_ sender: NSMenuItem) {
		guard let payload = sender.representedObject as? [String: String],
			let artist = payload["artist"]
		else { return }

		Task {
			await LinkManager.shared.openArtist(artist: artist)
		}
	}

	@objc func openTrackPage(_ sender: NSMenuItem) {
		guard let payload = sender.representedObject as? [String: String],
			let artist = payload["artist"],
			let title = payload["title"]
		else { return }

		let album = payload["album"].flatMap { $0.isEmpty ? nil : $0 }
		Task {
			await LinkManager.shared.openTrack(artist: artist, track: title, album: album)
		}
	}

	// MARK: - Last.fm Actions

	@objc func openLastFmProfile() {
		guard let username = LastFmManager.shared.username else { return }
		if let url = URL(string: "https://www.last.fm/user/\(username)") {
			NSWorkspace.shared.open(url)
		}
	}

	// MARK: - ListenBrainz Actions

	@objc func openListenBrainzProfile() {
		if let url = ListenBrainzManager.shared.profileURL { NSWorkspace.shared.open(url) }
	}
}
