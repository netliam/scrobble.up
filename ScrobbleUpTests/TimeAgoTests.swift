import Foundation
import Testing
@testable import scrobble_up

struct TimeAgoTests {
	@Test func shortLabels() {
		let now = Date()
		func ago(_ seconds: TimeInterval) -> String {
			RecentTracksUpdater.timeAgo(now.addingTimeInterval(-seconds), now: now)
		}
		#expect(ago(20) == "now")
		#expect(ago(13 * 60) == "13m")
		#expect(ago(59 * 60 + 59) == "59m")
		#expect(ago(5 * 3600) == "5h")
		#expect(ago(3 * 86400) == "3d")
	}
}
