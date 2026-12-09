//
//  WidgetTemplate.swift
//  scrobble.up
//
//  Templates (`"{track.artist} — {track.album|Unknown}"`) and conditions for widgets.
//

import Foundation

/// The data keys widgets can use. Checked when a file loads, so typos are errors.
enum WidgetKeys {
	static let strings: Set<String> = [
		"track.title", "track.artist", "track.album", "track.elapsed", "track.duration",
		"track.remaining", "player.name",
	]
	static let bools: Set<String> = [
		"track.loved", "player.isPlaying", "hovering", "trackChanged", "canLove",
	]
}

/// What templates and conditions read from; `WidgetContext` in the app, a dictionary in tests.
protocol WidgetValues {
	func string(_ key: String) -> String?
	func bool(_ key: String) -> Bool
}

struct WidgetTemplate: Decodable, Equatable {
	enum Part: Equatable {
		case literal(String)
		case value(key: String, fallback: String)
	}

	let parts: [Part]

	init(from decoder: Decoder) throws {
		let c = try decoder.singleValueContainer()
		do {
			parts = try Self.parse(c.decode(String.self))
		} catch let error as WidgetDefinitionError {
			throw DecodingError.dataCorruptedError(in: c, debugDescription: error.message)
		}
	}

	init(parsing string: String) throws {
		parts = try Self.parse(string)
	}

	func render(_ values: WidgetValues) -> String {
		parts.map { part in
			switch part {
			case .literal(let text): text
			case .value(let key, let fallback): values.string(key) ?? fallback
			}
		}
		.joined()
	}

	private static func parse(_ string: String) throws -> [Part] {
		var parts: [Part] = []
		var rest = Substring(string)
		while let open = rest.firstIndex(of: "{") {
			if open > rest.startIndex { parts.append(.literal(String(rest[..<open]))) }
			guard let close = rest[open...].firstIndex(of: "}") else {
				throw WidgetDefinitionError(message: "missing \"}\" in \"\(string)\"")
			}
			let body = rest[rest.index(after: open)..<close]
			let pieces = body.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
			let key = pieces[0].trimmingCharacters(in: .whitespaces)
			guard WidgetKeys.strings.contains(key) else {
				throw WidgetDefinitionError(message: "unknown value \"{\(key)}\"")
			}
			parts.append(.value(key: key, fallback: pieces.count > 1 ? String(pieces[1]) : ""))
			rest = rest[rest.index(after: close)...]
		}
		if !rest.isEmpty { parts.append(.literal(String(rest))) }
		return parts
	}
}

/// `"hovering"`, `{"not": c}`, `{"all": [c]}`, `{"any": [c]}` or `{"has": "track.album"}`.
indirect enum WidgetCondition: Decodable, Equatable {
	case key(String)
	case not(WidgetCondition)
	case all([WidgetCondition])
	case any([WidgetCondition])
	case has(String)

	private enum CodingKeys: String, CodingKey { case not, all, any, has }

	init(from decoder: Decoder) throws {
		if let key = try? decoder.singleValueContainer().decode(String.self) {
			guard WidgetKeys.bools.contains(key) else {
				throw DecodingError.dataCorrupted(
					.init(codingPath: decoder.codingPath, debugDescription: "unknown condition \"\(key)\""))
			}
			self = .key(key)
			return
		}
		let c = try decoder.container(keyedBy: CodingKeys.self)
		if let inner = try c.decodeIfPresent(WidgetCondition.self, forKey: .not) {
			self = .not(inner)
		} else if let all = try c.decodeIfPresent([WidgetCondition].self, forKey: .all) {
			self = .all(all)
		} else if let any = try c.decodeIfPresent([WidgetCondition].self, forKey: .any) {
			self = .any(any)
		} else if let key = try c.decodeIfPresent(String.self, forKey: .has) {
			guard WidgetKeys.strings.contains(key) else {
				throw DecodingError.dataCorruptedError(
					forKey: .has, in: c, debugDescription: "unknown value \"\(key)\"")
			}
			self = .has(key)
		} else {
			throw DecodingError.dataCorrupted(
				.init(
					codingPath: decoder.codingPath,
					debugDescription: "expected a condition name or one of not, all, any, has"))
		}
	}

	func evaluate(_ values: WidgetValues) -> Bool {
		switch self {
		case .key(let key): values.bool(key)
		case .not(let inner): !inner.evaluate(values)
		case .all(let conditions): conditions.allSatisfy { $0.evaluate(values) }
		case .any(let conditions): conditions.contains { $0.evaluate(values) }
		case .has(let key): !(values.string(key) ?? "").isEmpty
		}
	}
}
