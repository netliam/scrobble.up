import Foundation
import Testing
@testable import scrobble_up

private func widgetJSON(name: String, text: String = "{track.title}") -> String {
	"""
	{
		"format": 1,
		"name": "\(name)",
		"size": { "width": 100, "height": 40 },
		"root": { "type": "text", "text": "\(text)" }
	}
	"""
}

@MainActor
@Suite(.serialized)
struct WidgetLibraryTests {
	let folder = FileManager.default.temporaryDirectory.appending(path: "widgets-\(UUID().uuidString)")

	/// Runs `body` with the selection restored afterwards, so tests don't change real settings.
	private func withSelection(_ body: () throws -> Void) rethrows {
		let saved = UserDefaults.standard.get(\.selectedWidget)
		defer {
			UserDefaults.standard.set(saved, for: \.selectedWidget)
			try? FileManager.default.removeItem(at: folder)
		}
		try body()
	}

	private func write(_ text: String, to file: String, modified: Date = Date()) throws {
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		let url = folder.appending(path: file)
		try Data(text.utf8).write(to: url)
		try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
	}

	@Test func builtInsLoadAndUserFilesAppear() throws {
		try withSelection {
			try write(widgetJSON(name: "Mine"), to: "Mine.json")
			let library = WidgetLibrary(folder: folder)

			#expect(library.entries.map(\.name) == WidgetLibrary.builtInNames + ["Mine"])
			for entry in library.entries {
				if case .failure(let error) = entry.result { Issue.record("\(entry.id): \(error.message)") }
			}
		}
	}

	@Test func savingChangesShowsUpAndBrokenFilesKeepTheLastGoodVersion() throws {
		try withSelection {
			try write(widgetJSON(name: "Mine"), to: "Mine.json", modified: .now.addingTimeInterval(-60))
			let library = WidgetLibrary(folder: folder)
			library.selectedID = "user:Mine.json"
			#expect(library.current.name == "Mine")

			try write(widgetJSON(name: "Mine v2"), to: "Mine.json", modified: .now.addingTimeInterval(-30))
			library.reload()
			#expect(library.current.name == "Mine v2")

			try write(widgetJSON(name: "Broken", text: "{track.titel}"), to: "Mine.json")
			library.reload()
			guard case .failure(let error) = library.selectedEntry?.result else {
				Issue.record("broken file should fail to load")
				return
			}
			#expect(error.message.contains("track.titel"))
			#expect(library.current.name == "Mine v2")
		}
	}

	@Test func missingSelectionFallsBackToArtwork() throws {
		try withSelection {
			let library = WidgetLibrary(folder: folder)
			library.selectedID = "user:Gone.json"
			#expect(library.current.name == "Artwork")
		}
	}

	@Test func duplicateKeepsTheFileAsWrittenAndRenamesIt() throws {
		try withSelection {
			let library = WidgetLibrary(folder: folder)
			let artwork = try #require(library.entries.first { $0.id == "builtin:Artwork" })

			let first = try library.duplicate(artwork)
			let second = try library.duplicate(artwork)

			#expect(first.lastPathComponent == "Artwork Copy.json")
			#expect(second.lastPathComponent == "Artwork Copy 2.json")
			#expect(library.selectedID == "user:Artwork Copy 2.json")
			#expect(library.current.name == "Artwork Copy 2")
			// Same layout as the built-in, apart from the name.
			let original = try String(
				contentsOf: Bundle.main.url(forResource: "Artwork", withExtension: "json")!, encoding: .utf8)
			let copy = try String(contentsOf: first, encoding: .utf8)
			#expect(copy == original.replacingOccurrences(of: #""name": "Artwork""#, with: #""name": "Artwork Copy""#))
		}
	}
}

struct WidgetPlaybackTests {
	@Test func positionMovesOnlyWhilePlayingAndStopsAtTheEnd() {
		let start = Date()
		var playback = AppState.Playback(isPlaying: true, duration: 200, elapsed: 30, updatedAt: start)
		#expect(playback.elapsed(at: start.addingTimeInterval(10)) == 40)
		#expect(playback.elapsed(at: start.addingTimeInterval(500)) == 200)

		playback.isPlaying = false
		#expect(playback.elapsed(at: start.addingTimeInterval(10)) == 30)
	}

	@Test func timesAreFormattedLikePlayers() {
		#expect(WidgetContext.Values.time(0) == "0:00")
		#expect(WidgetContext.Values.time(187.9) == "3:07")
		#expect(WidgetContext.Values.time(3727) == "1:02:07")
	}
}
