import Foundation
import Testing
@testable import scrobble_up

struct MotionArtworkServiceTests {
	private struct Album {
		let title: String
		let artist: String
		let explicit: Bool
	}

	private func matches(_ items: [Album], album: String, artist: String) -> [String] {
		MotionArtworkService.matches(
			items, album: album, artist: artist,
			title: \.title, artistName: \.artist, isExplicit: \.explicit
		).map { "\($0.title)\($0.explicit ? " (E)" : "")" }
	}

	@Test func readsTheSquareVideoFromAnAlbumPage() {
		// Trimmed from a real music.apple.com album page.
		let page = #"""
			…"editorialVideo":{"motionDetailSquare":{"previewFrame":{"bgColor":"000000","url":"https://is1-ssl.mzstatic.com/a/{w}x{h}bb.{f}","width":3840},"video":"https://mvod.itunes.apple.com/itunes-assets/HLSMusic112/v4/06/P479062605_default.m3u8"},"motionDetailTall":{"video":"https://mvod.itunes.apple.com/tall.m3u8"}}…
			"""#
		#expect(
			MotionArtworkService.squareVideo(inAlbumPage: page)?.absoluteString
				== "https://mvod.itunes.apple.com/itunes-assets/HLSMusic112/v4/06/P479062605_default.m3u8")
	}

	@Test func pagesWithoutAMovingCoverGiveNil() {
		#expect(MotionArtworkService.squareVideo(inAlbumPage: #"<html>"video":"https://x/a.m3u8"</html>"#) == nil)
	}

	@Test func matchesPreferExactTitlesAndExplicitEditions() {
		let results = [
			Album(title: "RENAISSANCE", artist: "Beyoncé", explicit: false),
			Album(title: "Renaissance", artist: "Jordi Savall", explicit: false),
			Album(title: "RENAISSANCE (Deluxe)", artist: "Beyoncé", explicit: true),
			Album(title: "RENAISSANCE", artist: "Beyoncé", explicit: true),
		]
		#expect(
			matches(results, album: "Renaissance", artist: "Beyonce")
				== ["RENAISSANCE (E)", "RENAISSANCE", "RENAISSANCE (Deluxe) (E)"])
	}

	@Test func nothingMatchesAnotherArtistsAlbum() {
		let results = [Album(title: "Brat", artist: "Someone Else", explicit: true)]
		#expect(matches(results, album: "BRAT", artist: "Charli xcx").isEmpty)
	}
}
