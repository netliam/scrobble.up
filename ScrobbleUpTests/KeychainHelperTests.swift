import Foundation
import Security
import Testing
@testable import scrobble_up

/// The app under test never touches the keychain (see `KeychainHelper.isRunningTests`).
struct KeychainTestModeTests {
	@Test func sharedHelperStaysInMemoryUnderTests() {
		#expect(KeychainHelper.isRunningTests)

		let key = "test_memory_\(UUID().uuidString)"
		KeychainHelper.shared.set("token-123", for: key)
		#expect(KeychainHelper.shared.get(key) == "token-123")

		KeychainHelper.shared.remove(key)
		#expect(KeychainHelper.shared.get(key) == nil)
	}
}

/// These use the real keychain, so they only run when asked for:
/// `TEST_RUNNER_KEYCHAIN_TESTS=1 xcodebuild test …` (xcodebuild passes TEST_RUNNER_-prefixed
/// variables on to the tests without the prefix).
@Suite(.enabled(if: ProcessInfo.processInfo.environment["KEYCHAIN_TESTS"] != nil))
struct KeychainHelperTests {
	private let keychain = KeychainHelper(inMemory: false)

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

		keychain.remove(key)

		#expect(keychain.get(key) == nil)
	}

	/// Builds without a provisioning profile also cover the file-based fallback here.
	@Test func valueSurvivesSetGetAndRemove() {
		let key = "test_roundtrip_\(UUID().uuidString)"
		keychain.set("token-123", for: key)
		#expect(keychain.get(key) == "token-123")
		keychain.remove(key)
		#expect(keychain.get(key) == nil)
	}
}
