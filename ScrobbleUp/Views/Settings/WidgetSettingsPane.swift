//
//  WidgetSettingsPane.swift
//  scrobble.up
//

import SwiftUI

struct WidgetSettingsPane: View {
	@AppStorage(\.showDesktopWidget) private var showDesktopWidget
	@AppStorage(\.widgetWindowBehavior) private var widgetWindowBehavior
	@AppStorage(\.selectedWidget) private var selectedWidget
	@AppStorage(\.motionArtwork) private var motionArtwork
	@ObservedObject private var library: WidgetLibrary = .shared
	@State private var duplicateError: String?

	var body: some View {
		Form {
			Section {
				Toggle("Show widget", isOn: $showDesktopWidget)

				if showDesktopWidget {
					Picker("Widget window behavior", selection: $widgetWindowBehavior) {
						Text("Desktop").tag(WidgetWindowBehavior.desktop)
						Divider()
						Text("Above").tag(WidgetWindowBehavior.above)
						Text("Stuck").tag(WidgetWindowBehavior.stuck)
						Text("Standard Window").tag(WidgetWindowBehavior.standardWindow)
					}
					Text(widgetWindowBehaviorDescription)
						.font(.caption)
						.foregroundColor(.secondary)
				}
			}
			Section("Style") {
				Picker("Widget", selection: $selectedWidget) {
					ForEach(library.entries.filter(\.isBuiltIn)) { Text($0.name).tag($0.id) }
					let userEntries = library.entries.filter { !$0.isBuiltIn }
					if !userEntries.isEmpty {
						Divider()
						ForEach(userEntries) { Text($0.name).tag($0.id) }
					}
				}
				if let entry = library.selectedEntry { status(of: entry) }

				Toggle("Play moving album covers", isOn: $motionArtwork)
				Text(
					"Shows Apple Music's animated cover when an album has one. Needs Apple Music access, and loads the album's page from music.apple.com."
				)
				.font(.caption)
				.foregroundColor(.secondary)

				HStack {
					Button("Duplicate") { duplicateSelected() }
						.disabled(library.selectedEntry == nil)
					Button("Show Widgets Folder") { library.revealFolder() }
				}
				Text(
					"Duplicate makes an editable copy in the widgets folder. Changes to files there show up as soon as you save, and widget files you add to the folder appear in this list."
				)
				.font(.caption)
				.foregroundColor(.secondary)
				if let duplicateError {
					Text(duplicateError).font(.caption).foregroundStyle(.red)
				}
			}
		}
		.formStyle(.grouped)
	}

	@ViewBuilder private func status(of entry: WidgetLibrary.Entry) -> some View {
		switch entry.result {
		case .failure(let error):
			Label {
				Text("Couldn't load \(entry.url?.lastPathComponent ?? entry.name): \(error.message). The last version that worked stays on screen.")
			} icon: {
				Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
			}
			.font(.caption)
		case .success(let definition) where !definition.warnings.isEmpty:
			Label {
				Text(definition.warnings.joined(separator: "\n"))
			} icon: {
				Image(systemName: "info.circle").foregroundStyle(.secondary)
			}
			.font(.caption)
			.foregroundStyle(.secondary)
		case .success:
			EmptyView()
		}
	}

	private func duplicateSelected() {
		guard let entry = library.selectedEntry else { return }
		do {
			try library.duplicate(entry)
			duplicateError = nil
		} catch {
			duplicateError = "Couldn't duplicate \(entry.name): \(error.localizedDescription)"
		}
	}

	private var widgetWindowBehaviorDescription: String {
		switch widgetWindowBehavior {
		case .above:
			return
				"The widget will always stay on top of all other windows, floating above your workspace."
		case .stuck:
			return
				"The widget will stick to one position on the desktop and cannot be moved or interacted with."
		case .desktop:
			return
				"The widget will stick to the desktop and will never go over another window, staying behind your active apps."
		case .standardWindow:
			return
				"The widget will behave like a regular window with the ability to go over other windows."
		}
	}
}

#Preview {
	WidgetSettingsPane()
}
