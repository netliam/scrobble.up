//
//  AppState.swift
//  ScrobbleUp
//
//  Created by Liam Smith-Gales on 12/25/25.
//

import AppKit
import Combine
import KeyboardShortcuts

@MainActor
class AppState: ObservableObject {

	static let shared = AppState()

	struct CurrentTrack {
		var image: NSImage? = nil
		var title: String = "-"
		var artist: String = "-"
		var album: String? = nil
	}

	@Published var currentTrack = CurrentTrack()
	@Published var currentActivePlayer: MusicSource?

	var isCurrentTrackFavorited: Bool {
		PlayerManager.shared.isCurrentTrackFavorited
	}

	private let lastFm: LastFmManager = .shared
	private let listenBrainz: ListenBrainzManager = .shared
	private let appleMusic: AppleMusicManager = .shared
	private let notifications: NotificationsController = .shared
	private let playerManager: PlayerManager = .shared

	init() {
		KeyboardShortcuts.onKeyUp(for: .loveTrack) { [self] in
			Task {
				await playerManager.setFavoriteState()
			}
		}
		KeyboardShortcuts.onKeyUp(for: .bringPlayerToFront) { [self] in
			playerManager.bringPlayerToFront()
		}
	}

	private(set) var settingsWindowController: SettingsWindowController?

	func openSettings(pane: SettingsPane? = nil) {
		if settingsWindowController == nil {
			settingsWindowController = SettingsWindowController()
		}
		settingsWindowController?.show(pane: pane)
		settingsWindowController?.window?.orderFrontRegardless()
	}
}
