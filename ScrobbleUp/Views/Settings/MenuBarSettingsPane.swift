//
//  MenuBarSettingsPane.swift
//  scrobble.up
//

import SwiftUI

struct MenuBarSettingsPane: View {
	@AppStorage(\.menuBarStyle) private var menuBarStyle
	@AppStorage(\.showCurrentTrackInStatusBar) private var showCurrentTrack
	@AppStorage(\.showAlbumNameInStatusBar) private var showAlbumName
	@AppStorage(\.showPlayerStats) private var showPlayerStats
	@AppStorage(\.playerStatsService) private var playerStatsService

	var body: some View {
		Form {
			Section("Style") {
				Picker("Menu bar style", selection: $menuBarStyle) {
					Text("Player").tag(MenuBarStyle.player)
					Text("Listen History").tag(MenuBarStyle.listenHistory)
				}
				.pickerStyle(.segmented)
			}
			Section("Player") {
				Toggle("Show stats", isOn: $showPlayerStats)
				Picker("Stats from", selection: $playerStatsService) {
					ForEach(ScrobblerService.allCases, id: \.self) { Text($0.displayName).tag($0) }
				}
				.disabled(!showPlayerStats)
				Text("Shows your profile, counts and a Love button below Recently Played, when you're signed in to that service.")
					.font(.caption)
					.foregroundStyle(.secondary)
			}
			Section("Status Bar") {
				Toggle("Show current track in status bar", isOn: $showCurrentTrack)
					.onChange(of: showCurrentTrack) { _, newValue in
						if !newValue { showAlbumName = false }
					}
				Toggle("Show album name", isOn: $showAlbumName)
					.disabled(!showCurrentTrack)
			}
		}
		.formStyle(.grouped)
	}
}

#Preview {
	MenuBarSettingsPane()
}
