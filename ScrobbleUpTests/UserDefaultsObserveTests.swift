import Combine
import Foundation
import Testing
@testable import scrobble_up

struct UserDefaultsObserveTests {
	/// A change to another key used to fire every observer once, which re-entered
	/// status bar layout and crashed.
	@Test func otherKeysDoNotFire() {
		var calls: [Bool] = []
		let observer = UserDefaults.standard.observe(\.showSimilar) { calls.append($0) }
		defer { observer.cancel() }

		UserDefaults.standard.set(UUID().uuidString, forKey: "UserDefaultsObserveTests.other")
		UserDefaults.standard.removeObject(forKey: "UserDefaultsObserveTests.other")

		#expect(calls == [UserDefaults.standard.get(\.showSimilar)])
	}
}
