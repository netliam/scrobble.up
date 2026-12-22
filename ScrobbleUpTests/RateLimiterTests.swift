import Foundation
import Testing
@testable import scrobble_up

struct RateLimiterTests {
	@Test func concurrentCallersAreSpacedOut() async {
		let limiter = RateLimiter(minimumInterval: .milliseconds(100))
		let clock = ContinuousClock()
		let start = clock.now

		let finishTimes = await withTaskGroup(of: Duration.self) { group in
			for _ in 0..<4 {
				group.addTask {
					await limiter.waitIfNeeded()
					return clock.now - start
				}
			}
			return await group.reduce(into: []) { $0.append($1) }.sorted()
		}

		// Four callers at once get the 0, 100, 200 and 300 ms slots. Sleeps never wake early but
		// can wake late under load, so only each caller's earliest time is checked.
		for (index, time) in finishTimes.enumerated() {
			#expect(time >= .milliseconds(100 * index))
		}
	}
}
