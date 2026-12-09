import Foundation
import Testing
@testable import scrobble_up

private struct Values: WidgetValues {
	var strings: [String: String] = [:]
	var bools: Set<String> = []
	func string(_ key: String) -> String? { strings[key] }
	func bool(_ key: String) -> Bool { bools.contains(key) }
}

private func decode(_ json: String) throws -> WidgetDefinition {
	try WidgetDefinition.decode(Data(json.utf8))
}

/// A widget whose root is `node`.
private func widget(_ node: String) -> String {
	#"{"format": 1, "name": "Test", "size": {"width": 100, "height": 100}, "root": \#(node)}"#
}

struct WidgetDefinitionTests {
	@Test func builtInArtworkWidgetLoads() throws {
		let definition = try WidgetDefinition.builtIn("Artwork")
		#expect(definition.name == "Artwork")
		guard case .stack(.z, _, _, let children) = definition.root.kind else {
			Issue.record("root should be a z-stack")
			return
		}
		#expect(children.count == 4)
	}

	@Test func artworkMotionDefaultsOff() throws {
		let plain = try decode(widget(#"{"type": "artwork"}"#))
		let moving = try decode(widget(#"{"type": "artwork", "motion": true}"#))
		guard case .artwork(_, let plainMotion) = plain.root.kind,
			case .artwork(_, let movingMotion) = moving.root.kind
		else {
			Issue.record("roots should be artwork nodes")
			return
		}
		#expect(!plainMotion)
		#expect(movingMotion)
		#expect(moving.warnings.isEmpty)
	}

	@Test func templatesFillInValuesAndFallbacks() throws {
		let template = try WidgetTemplate(parsing: "{track.artist} — {track.album|Unknown album}!")
		let values = Values(strings: ["track.artist": "TV Girl"])
		#expect(template.render(values) == "TV Girl — Unknown album!")
	}

	@Test func conditionsCombine() throws {
		let definition = try decode(
			widget(
				#"{"type": "spacer", "visible": {"all": ["hovering", {"not": "track.loved"}, {"has": "track.album"}]}}"#
			))
		let condition = try #require(definition.root.modifiers.visible)

		#expect(condition.evaluate(Values(strings: ["track.album": "X"], bools: ["hovering"])))
		#expect(!condition.evaluate(Values(strings: ["track.album": "X"], bools: ["hovering", "track.loved"])))
		#expect(!condition.evaluate(Values(strings: ["track.album": ""], bools: ["hovering"])))
	}

	@Test(arguments: [
		(#"{"type": "button"}"#, #"root.type: unknown node type "button""#),
		(#"{"type": "text", "text": "{track.titel}"}"#, #"root.text: unknown value "{track.titel}""#),
		(
			#"{"type": "stack", "children": [{"type": "text", "text": "a", "font": {"size": 12, "weight": "heavyy"}}]}"#,
			#"root.children[0].font.weight: unknown weight "heavyy""#
		),
		(#"{"type": "spacer", "visible": "playing"}"#, #"root.visible: unknown condition "playing""#),
		(##"{"type": "spacer", "background": "#12345"}"##, ##"root.background: unknown color "#12345""##),
	])
	func invalidFilesExplainWhere(node: String, message: String) {
		#expect(throws: WidgetDefinitionError(message: message)) { try decode(widget(node)) }
	}

	@Test func builtInsAllLoad() throws {
		for name in WidgetLibrary.builtInNames {
			let definition = try WidgetDefinition.builtIn(name)
			#expect(definition.warnings.isEmpty, "\(name): \(definition.warnings)")
		}
	}

	@Test func unknownKeysAreWarningsNotErrors() throws {
		let definition = try decode(
			#"{"format": 1, "name": "T", "size": {"width": 1, "height": 1}, "colour": 1, "root": {"type": "stack", "children": [{"type": "spacer", "backgroud": "red"}]}}"#
		)
		#expect(definition.warnings == [#"unknown key "colour""#, #"root.children[0]: unknown key "backgroud""#])
	}

	@Test func oversizedTreesAreRejected() {
		let deep = (0..<40).reduce(#"{"type": "spacer"}"#) { inner, _ in #"{"type": "stack", "children": [\#(inner)]}"# }
		#expect(throws: WidgetDefinitionError(message: "nested more than 32 levels deep")) {
			try decode(widget(deep))
		}
		let spacers = Array(repeating: #"{"type": "spacer"}"#, count: 600).joined(separator: ",")
		#expect(throws: WidgetDefinitionError(message: "more than 500 nodes")) {
			try decode(widget(#"{"type": "stack", "children": [\#(spacers)]}"#))
		}
	}

	@Test func newerFormatsAreRejected() {
		let json = #"{"format": 2, "name": "T", "size": {"width": 1, "height": 1}, "root": {"type": "spacer"}}"#
		#expect(throws: WidgetDefinitionError(message: "format: format 2 needs a newer version of the app")) {
			try decode(json)
		}
	}
}
