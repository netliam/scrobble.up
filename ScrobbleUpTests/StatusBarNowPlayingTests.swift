import Testing
@testable import scrobble_up

struct StatusBarNowPlayingTests {
	@Test func formatSplitsIntoLiteralsAndTokens() {
		let (literals, tokens) = StatusBarNowPlayingView.segments("{title} by {artist}{bogus}")
		#expect(literals == ["", " by ", "{bogus}"])
		#expect(tokens == ["title", "artist"])
	}

	@Test func emptyTokensDropTheirSeparators() {
		let values = ["title": "King of Echo Park", "artist": "", "album": nil] as [String: String?]
		let visible = StatusBarNowPlayingView.visibleSegments("{title} - {artist} - {album}") {
			values[$0] ?? nil
		}
		#expect(visible.literals == ["", ""])
		#expect(visible.tokens == ["title"])
		let leading = StatusBarNowPlayingView.visibleSegments("{album} - {title}") {
			$0 == "title" ? "Song" : nil
		}
		#expect(leading.literals == ["", ""])
	}

	@Test func chipsRoundTrip() {
		for format in ["{title} by {artist} From {album}", "a{title}{album}b - ", "", "{nope}"] {
			let text = TokenFormatField.attributed(format)
			#expect(TokenFormatField.format(of: text) == format)
		}
		// One character per chip, so arrows and Backspace treat it as a unit.
		#expect(TokenFormatField.attributed("{title} by {artist}").length == 6)
	}

	@Test func styleRoundTrips() {
		let style = StatusBarTextStyle(design: .mono, weight: .bold, italic: true)
		#expect(StatusBarTextStyle(rawValue: style.rawValue) == style)
		#expect(StatusBarTextStyle(rawValue: "nope") == nil)
	}

	@Test func orderParsesAndMoves() {
		// "controls" is the old single part; its buttons come back in their default order.
		#expect(StatusBarPart.parse("text,controls") == [.text, .artwork, .previous, .playPause, .next, .love])
		#expect(StatusBarPart.move(.next, to: .artwork, in: "artwork,text,previous,playPause,next,love")
			== "next,artwork,text,previous,playPause,love")
	}
}
