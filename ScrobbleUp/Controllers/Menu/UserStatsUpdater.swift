//
//  UserStatsUpdater.swift
//  ScrobbleUp
//
//  Created by Liam Smith-Gales on 1/6/26.
//

import AppKit
import Foundation
import LastFM

/// A signed-in user's numbers on one service, for the menu and the player's stats card.
struct UserStats: Equatable {
	let name: String
	let scrobbles: UInt
	/// Last.fm only.
	let artists: UInt?
	let loved: UInt
	let avatar: URL?
}

final class UserStatsUpdater {

	private let lastFm = LastFmManager.shared
	private let listenBrainz = ListenBrainzManager.shared

	/// nil when signed out or the request failed.
	func fetchStats(for service: ScrobblerService) async -> UserStats? {
		switch service {
		case .lastFm:
			async let userInfo = lastFm.fetchUserInfo()
			async let loved = lastFm.fetchLovedTracksCount()
			guard let info = await userInfo else { return nil }
			return UserStats(
				name: info.name, scrobbles: info.playcount, artists: info.artistCount,
				loved: await loved, avatar: info.image.medium)
		case .listenBrainz:
			guard let username = listenBrainz.username,
				let stats = await listenBrainz.stats.fetchUserStats()
			else { return nil }
			return UserStats(
				name: username, scrobbles: stats.listenCount, artists: nil,
				loved: stats.lovedTracksCount, avatar: nil)
		}
	}

	func updateUserStats(
		profileItem: NSMenuItem,
		scrobblesRow: MenuItemStatsRowView,
		artistsRow: MenuItemStatsRowView? = nil,
		lovedTracksRow: MenuItemStatsRowView,
		service: ScrobblerService
	) {
		Task {
			let stats = await fetchStats(for: service)
			await MainActor.run {
				profileItem.title = stats.map { "Open \($0.name)'s profile..." } ?? "Open profile..."
				scrobblesRow.updateValue(stats.map { Self.formatNumber($0.scrobbles) } ?? "—")
				artistsRow?.updateValue(stats?.artists.map(Self.formatNumber) ?? "—")
				lovedTracksRow.updateValue(stats.map { Self.formatNumber($0.loved) } ?? "—")
			}
		}
	}

	static func formatNumber(_ number: UInt) -> String {
		number.formatted(.number.grouping(.automatic))
	}
}
