import Foundation
import Security
import Testing
@testable import scrobble_up

struct KeychainHelperTests {
	@Test func removeAlsoDeletesLegacyItem() {
		let key = "test_legacy_\(UUID().uuidString)"
		let legacy: [String: Any] = [
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrService as String: "ScrobbleUp",
			kSecAttrAccount as String: key,
			kSecUseDataProtectionKeychain as String: false,
		]
		var add = legacy
		add[kSecValueData as String] = Data("old-session".utf8)
		#expect(SecItemAdd(add as CFDictionary, nil) == errSecSuccess)

		KeychainHelper.shared.remove(key)

		#expect(KeychainHelper.shared.get(key) == nil)
	}

	/// The test host has no provisioning profile, so this also covers the file-based fallback.
	@Test func valueSurvivesSetGetAndRemove() {
		let key = "test_roundtrip_\(UUID().uuidString)"
		KeychainHelper.shared.set("token-123", for: key)
		#expect(KeychainHelper.shared.get(key) == "token-123")
		KeychainHelper.shared.remove(key)
		#expect(KeychainHelper.shared.get(key) == nil)
	}
}
