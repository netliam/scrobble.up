//
//  WidgetLibrary.swift
//  scrobble.up
//
//  The built-in widgets plus the user's JSON files, and which one is shown.
//

import AppKit
import Combine
import Foundation

final class WidgetLibrary: ObservableObject {
	static let shared = WidgetLibrary()

	static let builtInNames = ["Artwork", "Compact", "Card"]

	struct Entry: Identifiable {
		/// "builtin:<name>" or "user:<file name>".
		let id: String
		/// The file in the widgets folder; nil for built-ins.
		let url: URL?
		let result: Result<WidgetDefinition, WidgetDefinitionError>

		var isBuiltIn: Bool { url == nil }

		var name: String {
			switch result {
			case .success(let definition): definition.name
			case .failure: url?.deletingPathExtension().lastPathComponent ?? id
			}
		}
	}

	@Published private(set) var entries: [Entry] = []
	/// What the widget window shows: the selected widget, or the last version of it that loaded.
	@Published private(set) var current: WidgetDefinition

	let folder: URL

	private let builtIns: [Entry]
	private var modificationDates: [URL: Date] = [:]
	private var userEntries: [URL: Entry] = [:]
	private var timer: Timer?
	/// Which file version `current` came from, so unrelated changes don't rebuild the widget.
	private var currentVersion = "builtin:Artwork"
	private var cancellables = Set<AnyCancellable>()

	init(folder: URL = WidgetLibrary.defaultFolder) {
		self.folder = folder
		builtIns = Self.builtInNames.map { name in
			Entry(
				id: "builtin:\(name)", url: nil,
				result: Result { try WidgetDefinition.builtIn(name) }
					.mapError { $0 as? WidgetDefinitionError ?? .init(message: $0.localizedDescription) })
		}
		// Artwork always loads (a test checks it), so there's always something to show.
		current = try! WidgetDefinition.builtIn("Artwork")

		reload()
		UserDefaults.standard.observe(\.selectedWidget) { [weak self] _ in self?.updateCurrent() }
			.store(in: &cancellables)
		// Editors save in different ways (in place, or a new file swapped in); checking
		// modification dates every second catches all of them and costs a few stat calls.
		timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
			MainActor.assumeIsolated { self?.reload() }
		}
	}

	static var defaultFolder: URL {
		URL.applicationSupportDirectory.appending(path: "Widgets", directoryHint: .isDirectory)
	}

	var selectedID: String {
		get { UserDefaults.standard.get(\.selectedWidget) }
		set { UserDefaults.standard.set(newValue, for: \.selectedWidget) }
	}

	var selectedEntry: Entry? { entries.first { $0.id == selectedID } }

	/// Rereads files whose modification date changed, and picks up added or removed ones.
	func reload() {
		let files =
			(try? FileManager.default.contentsOfDirectory(
				at: folder, includingPropertiesForKeys: [.contentModificationDateKey],
				options: .skipsHiddenFiles)) ?? []
		let jsonFiles = files.filter { $0.pathExtension.lowercased() == "json" }

		var changed = Set(userEntries.keys) != Set(jsonFiles)
		var next: [URL: Entry] = [:]
		for url in jsonFiles {
			let modified =
				(try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
				.contentModificationDate ?? .distantPast
			if let existing = userEntries[url], modificationDates[url] == modified {
				next[url] = existing
				continue
			}
			modificationDates[url] = modified
			next[url] = Entry(
				id: "user:\(url.lastPathComponent)", url: url,
				result: Result { try WidgetDefinition.decode(Data(contentsOf: url)) }
					.mapError {
						$0 as? WidgetDefinitionError ?? .init(message: $0.localizedDescription)
					})
			changed = true
		}
		guard changed || entries.isEmpty else { return }

		userEntries = next
		entries =
			builtIns
			+ next.values.sorted {
				$0.name.localizedStandardCompare($1.name) == .orderedAscending
			}
		updateCurrent()
	}

	private func updateCurrent() {
		// A broken or deleted file keeps the last good version on screen; an unknown
		// selection (say, a file that was removed) falls back to Artwork.
		let entry = selectedEntry ?? builtIns[0]
		guard case .success(let definition) = entry.result else { return }
		let version = "\(entry.id)|\(entry.url.flatMap { modificationDates[$0] } ?? .distantPast)"
		guard version != currentVersion else { return }
		currentVersion = version
		current = definition
	}

	// MARK: - Actions

	/// Copies a widget into the folder as an editable file and selects it.
	@discardableResult
	func duplicate(_ entry: Entry) throws -> URL {
		let source =
			entry.url
			?? Bundle.main.url(forResource: String(entry.id.dropFirst("builtin:".count)), withExtension: "json")
		guard let source, let text = try? String(contentsOf: source, encoding: .utf8) else {
			throw WidgetDefinitionError(message: "couldn't read \(entry.name)")
		}
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

		// The name becomes the file name; "/" or "../" in a shared widget's name must not leave
		// the folder.
		let base = entry.name.replacingOccurrences(of: "/", with: "-")
			.replacingOccurrences(of: ":", with: "-")
		var name = "\(base) Copy"
		var counter = 2
		while FileManager.default.fileExists(atPath: folder.appending(path: "\(name).json").path) {
			name = "\(base) Copy \(counter)"
			counter += 1
		}
		let url = folder.appending(path: "\(name).json")
		try Self.renamed(text, to: name).write(to: url)

		reload()
		selectedID = "user:\(url.lastPathComponent)"
		return url
	}

	/// The file with its widget name changed, keeping the author's layout and key order.
	static func renamed(_ text: String, to name: String) throws -> Data {
		let escaped = String(data: try JSONEncoder().encode(name), encoding: .utf8)!
		// The top-level "name" comes before "root" in any sensibly written file.
		if let range = text.range(of: #""name"\s*:\s*"(?:[^"\\]|\\.)*""#, options: .regularExpression) {
			let data = Data(text.replacingCharacters(in: range, with: "\"name\": \(escaped)").utf8)
			if (try? WidgetDefinition.decode(data))?.name == name { return data }
		}
		// Otherwise rewrite it; the content is the same, only the formatting changes.
		guard var json = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
			throw WidgetDefinitionError(message: "not a widget file")
		}
		json["name"] = name
		return try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
	}

	func revealFolder() {
		try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		NSWorkspace.shared.activateFileViewerSelecting([selectedEntry?.url ?? folder])
	}
}
