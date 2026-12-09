import AppKit
import Testing
@testable import scrobble_up

@MainActor
struct SubmenuLoaderTests {
	@Test func loadsOnlyOnFirstOpen() {
		var loads = 0
		let loader = SubmenuLoader { loads += 1 }
		let menu = NSMenu()

		#expect(loads == 0)  // building the submenu costs nothing
		loader.menuWillOpen(menu)
		loader.menuWillOpen(menu)
		#expect(loads == 1)
	}
}
