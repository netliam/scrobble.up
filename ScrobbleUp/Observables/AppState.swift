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

	/// Where playback is. `elapsed` is the position at `updatedAt`, so nothing has to tick.
	struct Playback: Equatable {
		var isPlaying = false
		var duration: TimeInterval?
		var elapsed: TimeInterval = 0
		var updatedAt = Date()

		/// Shows a command's effect at once; MediaRemote's own report arrives a beat later and
		/// overwrites it.
		mutating func apply(isPlaying: Bool? = nil, elapsed: TimeInterval? = nil, at date: Date = Date()) {
			self.elapsed = elapsed ?? self.elapsed(at: date)
			if let isPlaying { self.isPlaying = isPlaying }
			updatedAt = date
		}

		func elapsed(at date: Date) -> TimeInterval {
			let position = isPlaying ? elapsed + date.timeIntervalSince(updatedAt) : elapsed
			return duration.map { min(position, $0) } ?? position
		}
	}

	@Published var currentTrack = CurrentTrack()
	@Published var playback = Playback()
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
