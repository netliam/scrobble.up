import Foundation
import Testing

@testable import scrobble_up

struct LinkManagerTests {
	@Test func storeLinksOpenInMusicAndCopyAsWebLinks() throws {
		let page = try #require(URLComponents(
			string: "https://music.apple.com/us/album/pushin-p/1604376321?i=1604376332&uo=4"))
		let app = try #require(LinkManager.musicAppURL(page))
		#expect(app.absoluteString == "music://music.apple.com/us/album/pushin-p/1604376321?i=1604376332")
		#expect(LinkManager.webURL(app)?.absoluteString
			== "https://music.apple.com/us/album/pushin-p/1604376321?i=1604376332")
	}

	@Test func artistLinkWithOnlyTrackingLosesItsQuery() throws {
		let page = try #require(URLComponents(string: "https://music.apple.com/us/artist/gunna/1236267297?uo=4"))
		#expect(LinkManager.musicAppURL(page)?.absoluteString == "music://music.apple.com/us/artist/gunna/1236267297")
	}
}
