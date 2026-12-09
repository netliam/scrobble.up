//
//  WidgetDefinition.swift
//  scrobble.up
//
//  The widget layout language: a JSON tree of native building blocks.
//  Spec: docs/widget-layout-language.md
//

import Foundation
import SwiftUI

struct WidgetDefinition: Decodable {
	static let supportedFormat = 1

	let format: Int
	let name: String
	let size: WidgetSize
	/// How long `trackChanged` stays true after the track changes, in seconds.
	let trackChangedDuration: Double
	let root: WidgetNode
	/// Keys the app doesn't know, with their JSON path; ignored, but likely typos.
	private(set) var warnings: [String] = []

	static let maxFileSize = 256 * 1024
	static let maxNodes = 500
	static let maxDepth = 32

	private enum CodingKeys: String, CodingKey {
		case format, name, size, trackChangedDuration, root
	}

	init(from decoder: Decoder) throws {
		let container = try decoder.container(keyedBy: CodingKeys.self)
		format = try container.decode(Int.self, forKey: .format)
		guard format <= Self.supportedFormat else {
			throw DecodingError.dataCorruptedError(
				forKey: .format, in: container,
				debugDescription: "format \(format) needs a newer version of the app")
		}
		name = try container.decode(String.self, forKey: .name)
		size = try container.decode(WidgetSize.self, forKey: .size)
		trackChangedDuration =
			try container.decodeIfPresent(Double.self, forKey: .trackChangedDuration) ?? 5
		root = try container.decode(WidgetNode.self, forKey: .root)
	}

	/// Decodes a widget file, turning decoding errors into one readable line with the JSON path.
	static func decode(_ data: Data) throws -> WidgetDefinition {
		guard data.count <= maxFileSize else {
			throw WidgetDefinitionError(message: "file is larger than \(maxFileSize / 1024) KB")
		}
		var definition: WidgetDefinition
		do {
			definition = try JSONDecoder().decode(WidgetDefinition.self, from: data)
		} catch let error as DecodingError {
			throw WidgetDefinitionError(error)
		}

		var nodes = 0
		func walk(_ node: WidgetNode, depth: Int) throws {
			nodes += 1
			guard nodes <= maxNodes else {
				throw WidgetDefinitionError(message: "more than \(maxNodes) nodes")
			}
			guard depth <= maxDepth else {
				throw WidgetDefinitionError(message: "nested more than \(maxDepth) levels deep")
			}
			if case .stack(_, _, _, let children) = node.kind {
				for child in children { try walk(child, depth: depth + 1) }
			}
		}
		try walk(definition.root, depth: 1)

		if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
			definition.warnings = unknownKeys(in: json)
		}
		return definition
	}

	private static let topLevelKeys: Set<String> = [
		"format", "name", "size", "trackChangedDuration", "root",
	]
	private static let nodeKeys: Set<String> = [
		"type", "axis", "spacing", "alignment", "children", "minLength", "text", "font", "color",
		"lineLimit", "contentMode", "motion", "name", "shape", "fill", "stroke", "style", "track",
		// modifiers
		"frame", "padding", "background", "cornerRadius", "clip", "shadow", "opacity", "visible",
		"transition", "action", "help",
	]

	/// Checks the top level and every node; values inside a key (fonts, frames…) aren't checked.
	private static func unknownKeys(in json: [String: Any]) -> [String] {
		var warnings = json.keys.filter { !topLevelKeys.contains($0) }.sorted()
			.map { "unknown key \"\($0)\"" }

		func walk(_ node: [String: Any], path: String) {
			for key in node.keys.sorted() where !nodeKeys.contains(key) {
				warnings.append("\(path): unknown key \"\(key)\"")
			}
			let children = node["children"] as? [[String: Any]] ?? []
			for (index, child) in children.enumerated() {
				walk(child, path: "\(path).children[\(index)]")
			}
		}
		if let root = json["root"] as? [String: Any] { walk(root, path: "root") }
		return warnings
	}

	/// A widget shipped in the app bundle, e.g. `Artwork.json`.
	static func builtIn(_ name: String) throws -> WidgetDefinition {
		guard let url = Bundle.main.url(forResource: name, withExtension: "json") else {
			throw WidgetDefinitionError(message: "no built-in widget named \(name)")
		}
		return try decode(Data(contentsOf: url))
	}
}

struct WidgetDefinitionError: LocalizedError, Equatable {
	let message: String
	var errorDescription: String? { message }

	init(message: String) { self.message = message }

	init(_ error: DecodingError) {
		func path(_ codingPath: [CodingKey]) -> String {
			codingPath.map { key in
				key.intValue.map { "[\($0)]" } ?? ".\(key.stringValue)"
			}
			.joined().trimmingCharacters(in: CharacterSet(charactersIn: "."))
		}
		switch error {
		case .keyNotFound(let key, let context):
			let at = path(context.codingPath)
			message = "\(at.isEmpty ? "" : at + ": ")missing \"\(key.stringValue)\""
		case .typeMismatch(_, let context), .valueNotFound(_, let context),
			.dataCorrupted(let context):
			let at = path(context.codingPath)
			message = "\(at.isEmpty ? "" : at + ": ")\(context.debugDescription)"
		@unknown default:
			message = error.localizedDescription
		}
	}
}

struct WidgetSize: Decodable {
	let width: Double
	let height: Double
}

// MARK: - Nodes

struct WidgetNode: Decodable {
	enum Kind {
		case stack(axis: StackAxis, spacing: CGFloat?, alignment: Alignment, children: [WidgetNode])
		case spacer(minLength: CGFloat?)
		case text(
			WidgetTemplate, font: WidgetFont?, color: WidgetColor?, lineLimit: Int?,
			alignment: TextAlignment)
		/// `motion` plays the album's moving cover over the still one when Apple Music has it.
		case artwork(contentMode: ContentMode, motion: Bool)
		case symbol(name: WidgetTemplate, font: WidgetFont?, color: WidgetColor?)
		case shape(WidgetShape, fill: WidgetFill?, stroke: WidgetColor?)
		/// Playback position from 0 to 1.
		case progress(style: ProgressStyle, color: WidgetColor?, track: WidgetColor?)
	}

	enum ProgressStyle: String, Decodable { case bar, ring }

	enum StackAxis: String, Decodable { case h, v, z }

	let kind: Kind
	let modifiers: WidgetModifiers

	private enum CodingKeys: String, CodingKey {
		case type, axis, spacing, alignment, children, minLength, text, font, color, lineLimit
		case contentMode, motion, name, shape, fill, stroke, style, track
	}

	init(from decoder: Decoder) throws {
		let c = try decoder.container(keyedBy: CodingKeys.self)
		let type = try c.decode(String.self, forKey: .type)
		switch type {
		case "stack":
			kind = .stack(
				axis: try c.decodeIfPresent(StackAxis.self, forKey: .axis) ?? .v,
				spacing: try c.decodeIfPresent(CGFloat.self, forKey: .spacing),
				alignment: try c.decodeIfPresent(WidgetAlignment.self, forKey: .alignment)?.value
					?? .center,
				children: try c.decodeIfPresent([WidgetNode].self, forKey: .children) ?? [])
		case "spacer":
			kind = .spacer(minLength: try c.decodeIfPresent(CGFloat.self, forKey: .minLength))
		case "text":
			let text = try c.decode(WidgetTemplate.self, forKey: .text)
			let font = try c.decodeIfPresent(WidgetFont.self, forKey: .font)
			let color = try c.decodeIfPresent(WidgetColor.self, forKey: .color)
			let lineLimit = try c.decodeIfPresent(Int.self, forKey: .lineLimit)
			let alignment = try c.decodeIfPresent(WidgetTextAlignment.self, forKey: .alignment)
			kind = .text(
				text, font: font, color: color, lineLimit: lineLimit,
				alignment: alignment?.value ?? .center)
		case "artwork":
			let mode = try c.decodeIfPresent(String.self, forKey: .contentMode) ?? "fill"
			guard let contentMode = ["fill": ContentMode.fill, "fit": .fit][mode] else {
				throw DecodingError.dataCorruptedError(
					forKey: .contentMode, in: c, debugDescription: "unknown content mode \"\(mode)\"")
			}
			kind = .artwork(
				contentMode: contentMode,
				motion: try c.decodeIfPresent(Bool.self, forKey: .motion) ?? false)
		case "symbol":
			kind = .symbol(
				name: try c.decode(WidgetTemplate.self, forKey: .name),
				font: try c.decodeIfPresent(WidgetFont.self, forKey: .font),
				color: try c.decodeIfPresent(WidgetColor.self, forKey: .color))
		case "shape":
			kind = .shape(
				try c.decode(WidgetShape.self, forKey: .shape),
				fill: try c.decodeIfPresent(WidgetFill.self, forKey: .fill),
				stroke: try c.decodeIfPresent(WidgetColor.self, forKey: .stroke))
		case "progress":
			kind = .progress(
				style: try c.decodeIfPresent(ProgressStyle.self, forKey: .style) ?? .bar,
				color: try c.decodeIfPresent(WidgetColor.self, forKey: .color),
				track: try c.decodeIfPresent(WidgetColor.self, forKey: .track))
		default:
			throw DecodingError.dataCorruptedError(
				forKey: .type, in: c, debugDescription: "unknown node type \"\(type)\"")
		}
		modifiers = try WidgetModifiers(from: decoder)
	}
}

/// Modifiers any node can have. The renderer applies them in this order.
struct WidgetModifiers: Decodable {
	var frame: WidgetFrame?
	var padding: WidgetInsets?
	var background: WidgetFill?
	var cornerRadius: Double?
	var clip: Bool?
	var shadow: WidgetShadow?
	var opacity: Double?
	var visible: WidgetCondition?
	var transition: WidgetTransition?
	var action: WidgetAction?
	var help: WidgetTemplate?
}

// MARK: - Values

/// A number, or `"fill"` for "as much as offered".
struct WidgetDimension: Decodable {
	let value: CGFloat

	init(from decoder: Decoder) throws {
		let c = try decoder.singleValueContainer()
		if let number = try? c.decode(Double.self) {
			value = number
		} else if try c.decode(String.self) == "fill" {
			value = .infinity
		} else {
			throw DecodingError.dataCorruptedError(in: c, debugDescription: "expected a number or \"fill\"")
		}
	}
}

struct WidgetFrame: Decodable {
	var width: Double?
	var height: Double?
	var maxWidth: WidgetDimension?
	var maxHeight: WidgetDimension?
	var alignment: WidgetAlignment?
}

struct WidgetAlignment: Decodable {
	let value: Alignment

	private static let names: [String: Alignment] = [
		"center": .center, "top": .top, "bottom": .bottom, "leading": .leading,
		"trailing": .trailing, "topLeading": .topLeading, "topTrailing": .topTrailing,
		"bottomLeading": .bottomLeading, "bottomTrailing": .bottomTrailing,
	]

	init(from decoder: Decoder) throws {
		let c = try decoder.singleValueContainer()
		let name = try c.decode(String.self)
		guard let value = Self.names[name] else {
			throw DecodingError.dataCorruptedError(in: c, debugDescription: "unknown alignment \"\(name)\"")
		}
		self.value = value
	}
}

struct WidgetTextAlignment: Decodable {
	let value: TextAlignment

	init(from decoder: Decoder) throws {
		let c = try decoder.singleValueContainer()
		let name = try c.decode(String.self)
		guard
			let value = ["leading": TextAlignment.leading, "center": .center, "trailing": .trailing][
				name]
		else {
			throw DecodingError.dataCorruptedError(
				in: c, debugDescription: "unknown text alignment \"\(name)\"")
		}
		self.value = value
	}
}

/// A number, `{top, leading, bottom, trailing}` or `{horizontal, vertical}`.
struct WidgetInsets: Decodable {
	let value: EdgeInsets

	private enum CodingKeys: String, CodingKey {
		case top, leading, bottom, trailing, horizontal, vertical
	}

	init(from decoder: Decoder) throws {
		if let all = try? decoder.singleValueContainer().decode(Double.self) {
			value = EdgeInsets(top: all, leading: all, bottom: all, trailing: all)
			return
		}
		let c = try decoder.container(keyedBy: CodingKeys.self)
		let horizontal = try c.decodeIfPresent(Double.self, forKey: .horizontal) ?? 0
		let vertical = try c.decodeIfPresent(Double.self, forKey: .vertical) ?? 0
		value = EdgeInsets(
			top: try c.decodeIfPresent(Double.self, forKey: .top) ?? vertical,
			leading: try c.decodeIfPresent(Double.self, forKey: .leading) ?? horizontal,
			bottom: try c.decodeIfPresent(Double.self, forKey: .bottom) ?? vertical,
			trailing: try c.decodeIfPresent(Double.self, forKey: .trailing) ?? horizontal)
	}
}

/// `"#RRGGBB"`, `"#RRGGBBAA"`, a system color name, or `{color, opacity}`.
struct WidgetColor: Decodable {
	let value: Color

	private static let names: [String: Color] = [
		"primary": .primary, "secondary": .secondary, "accent": .accentColor, "white": .white,
		"black": .black, "clear": .clear, "gray": .gray, "red": .red, "orange": .orange,
		"yellow": .yellow, "green": .green, "blue": .blue, "purple": .purple, "pink": .pink,
	]

	private enum CodingKeys: String, CodingKey { case color, opacity }

	init(from decoder: Decoder) throws {
		if let string = try? decoder.singleValueContainer().decode(String.self) {
			value = try Self.parse(string, decoder: decoder)
			return
		}
		let c = try decoder.container(keyedBy: CodingKeys.self)
		let base = try Self.parse(c.decode(String.self, forKey: .color), decoder: decoder)
		value = base.opacity(try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 1)
	}

	static func parse(_ string: String, decoder: Decoder) throws -> Color {
		if let named = names[string] { return named }
		let hex = string.hasPrefix("#") ? String(string.dropFirst()) : ""
		guard hex.count == 6 || hex.count == 8, let rgba = UInt64(hex, radix: 16) else {
			throw DecodingError.dataCorrupted(
				.init(codingPath: decoder.codingPath, debugDescription: "unknown color \"\(string)\""))
		}
		let full = hex.count == 6 ? rgba << 8 | 0xFF : rgba
		return Color(
			.sRGB,
			red: Double(full >> 24 & 0xFF) / 255,
			green: Double(full >> 16 & 0xFF) / 255,
			blue: Double(full >> 8 & 0xFF) / 255,
			opacity: Double(full & 0xFF) / 255)
	}
}

/// A color, `"material:<thickness>"`, `"artwork"`, or `{gradient: [colors], angle}`.
enum WidgetFill: Decodable {
	case color(Color)
	case material(Material)
	case gradient([Color], angle: Double)
	case artwork

	private enum CodingKeys: String, CodingKey { case gradient, angle, color }

	private static let materials: [String: Material] = [
		"ultraThin": .ultraThinMaterial, "thin": .thinMaterial, "regular": .regularMaterial,
		"thick": .thickMaterial, "ultraThick": .ultraThickMaterial,
	]

	init(from decoder: Decoder) throws {
		if let string = try? decoder.singleValueContainer().decode(String.self) {
			if string == "artwork" {
				self = .artwork
			} else if string.hasPrefix("material:") {
				let name = String(string.dropFirst("material:".count))
				guard let material = Self.materials[name] else {
					throw DecodingError.dataCorrupted(
						.init(
							codingPath: decoder.codingPath,
							debugDescription: "unknown material \"\(name)\""))
				}
				self = .material(material)
			} else {
				self = .color(try WidgetColor.parse(string, decoder: decoder))
			}
			return
		}
		let c = try decoder.container(keyedBy: CodingKeys.self)
		if c.contains(.gradient) {
			self = .gradient(
				try c.decode([WidgetColor].self, forKey: .gradient).map(\.value),
				angle: try c.decodeIfPresent(Double.self, forKey: .angle) ?? 90)
		} else {
			self = .color(try WidgetColor(from: decoder).value)
		}
	}
}

/// A text style name like `"headline"`, or `{size, weight, design}`.
struct WidgetFont: Decodable {
	let value: Font

	private static let styles: [String: Font] = [
		"largeTitle": .largeTitle, "title": .title, "title2": .title2, "title3": .title3,
		"headline": .headline, "subheadline": .subheadline, "body": .body, "callout": .callout,
		"footnote": .footnote, "caption": .caption, "caption2": .caption2,
	]
	private static let weights: [String: Font.Weight] = [
		"ultraLight": .ultraLight, "thin": .thin, "light": .light, "regular": .regular,
		"medium": .medium, "semibold": .semibold, "bold": .bold, "heavy": .heavy, "black": .black,
	]
	private static let designs: [String: Font.Design] = [
		"default": .default, "rounded": .rounded, "serif": .serif, "monospaced": .monospaced,
	]

	private enum CodingKeys: String, CodingKey { case size, weight, design }

	init(from decoder: Decoder) throws {
		if let name = try? decoder.singleValueContainer().decode(String.self) {
			guard let style = Self.styles[name] else {
				throw DecodingError.dataCorrupted(
					.init(codingPath: decoder.codingPath, debugDescription: "unknown text style \"\(name)\""))
			}
			value = style
			return
		}
		let c = try decoder.container(keyedBy: CodingKeys.self)
		let weightName = try c.decodeIfPresent(String.self, forKey: .weight) ?? "regular"
		let designName = try c.decodeIfPresent(String.self, forKey: .design) ?? "default"
		guard let weight = Self.weights[weightName] else {
			throw DecodingError.dataCorruptedError(
				forKey: .weight, in: c, debugDescription: "unknown weight \"\(weightName)\"")
		}
		guard let design = Self.designs[designName] else {
			throw DecodingError.dataCorruptedError(
				forKey: .design, in: c, debugDescription: "unknown design \"\(designName)\"")
		}
		value = .system(size: try c.decode(Double.self, forKey: .size), weight: weight, design: design)
	}
}

struct WidgetShadow: Decodable {
	var color: WidgetColor?
	var radius: Double
	var x: Double?
	var y: Double?
}

enum WidgetShape: String, Decodable {
	case rect, roundedRect, circle, capsule
}

enum WidgetTransition: String, Decodable {
	case fade, slide, scale
	case moveTop = "move-top"
	case moveBottom = "move-bottom"
}

enum WidgetAction: String, Decodable {
	case love, openTrackPage, openArtistPage, copyTrack
	case playPause, next, previous, openPlayer
}
