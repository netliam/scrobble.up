//
//  ExpiringDiskCache.swift
//  scrobble.up
//

import Foundation

/// A small JSON-file cache whose entries expire, so lookups survive relaunches.
final class ExpiringDiskCache<Value: Codable> {
	private struct Entry: Codable {
		let stored: Date
		let value: Value
	}

	private let url: URL
	private let lifetime: TimeInterval
	private var entries: [String: Entry]

	init(name: String, lifetime: TimeInterval, directory: URL = .cachesDirectory) {
		url = directory.appending(path: "\(name).json")
		self.lifetime = lifetime
		let saved = (try? Data(contentsOf: url))
			.flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
		entries = saved.filter { Date().timeIntervalSince($0.value.stored) < lifetime }
	}

	subscript(key: String) -> Value? {
		guard let entry = entries[key], isFresh(entry) else { return nil }
		return entry.value
	}

	func set(_ value: Value, for key: String) {
		entries[key] = Entry(stored: Date(), value: value)
		// Rewritten on each change: entries are a few names each, and changes come per track.
		try? FileManager.default.createDirectory(
			at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
		try? JSONEncoder().encode(entries).write(to: url, options: .atomic)
	}

	private func isFresh(_ entry: Entry) -> Bool {
		Date().timeIntervalSince(entry.stored) < lifetime
	}
}
