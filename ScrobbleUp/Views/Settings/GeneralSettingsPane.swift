//
//  GeneralSettingsPane.swift
//  ScrobbleUp
//
//  Created by Liam Smith-Gales on 12/23/25.
//

import LaunchAtLogin
import SwiftUI

struct GeneralSettingsPane: View {
	@StateObject private var updaterViewModel = UpdaterViewModel()

	@AppStorage(\.showIconInDock) private var showIconInDock
	@AppStorage(\.showArtworkInDock) private var showArtworkInDock
	@AppStorage(\.showCurrentTrackInStatusBar) private var showCurrentTrack
	@AppStorage(\.showAlbumNameInStatusBar) private var showAlbumName

	var body: some View {
		Form {
			Section("General") {
				LaunchAtLogin.Toggle {
					Text("Launch at login")
				}
				UpdateSettingsView(updaterViewModel: updaterViewModel)
			}
			Section("Dock") {
				Toggle("Show icon in dock", isOn: $showIconInDock)
					.onChange(of: showIconInDock) { oldValue, newValue in
						if !newValue {
							showArtworkInDock = false
						}
					}
				Toggle("Show artwork in dock", isOn: $showArtworkInDock)
					.disabled(!showIconInDock)
				if !showIconInDock {
					Text("To enable show artwork in dock you must also enable show icon in dock.")
						.font(.caption)
						.foregroundColor(.secondary)
				}
			}
			Section("Status Bar") {
				Toggle("Show current track in status bar", isOn: $showCurrentTrack)
					.onChange(of: showCurrentTrack) { oldValue, newValue in
						if !newValue {
							showAlbumName = false
						}
					}

				Toggle("Show album name", isOn: $showAlbumName)
					.disabled(!showCurrentTrack)
			}
		}
		.formStyle(.grouped)
	}

}

#Preview {
	GeneralSettingsPane()
}
