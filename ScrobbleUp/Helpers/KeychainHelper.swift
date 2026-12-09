import Foundation
import Security

/// Stores secrets in the data protection keychain. Its items belong to the app's
/// application identifier (team + bundle ID), not to one signed binary, so app
/// updates don't trigger the "wants to access the keychain" prompt.
final class KeychainHelper {
	static let shared = KeychainHelper(inMemory: isRunningTests)

	/// Tests run inside the app, and reading the keychain there pops a prompt for the user's
	/// saved logins that hangs the test run. Under tests, `shared` keeps values in memory.
	static var isRunningTests: Bool {
		ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
	}

	/// nil when backed by the real keychain.
	private var memory: [String: String]?

	init(inMemory: Bool) {
		memory = inMemory ? [:] : nil
	}

	private func query(_ key: String, dataProtection: Bool = true) -> [String: Any] {
		[
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrService as String: "ScrobbleUp",
			kSecAttrAccount as String: key,
			kSecUseDataProtectionKeychain as String: dataProtection,
		]
	}

	func set(_ value: String, for key: String) {
		if memory != nil {
			memory?[key] = value
			return
		}
		// Builds without a provisioning profile (e.g. some Xcode runs) can't use the data
		// protection keychain; fall back to the file-based one so the value still persists.
		var status = write(value, for: key)
		if status == errSecMissingEntitlement {
			status = write(value, for: key, dataProtection: false)
		}
		if status != errSecSuccess { print("Keychain: couldn't save \(key) (\(status))") }
	}

	func get(_ key: String) -> String? {
		if let memory { return memory[key] }
		if let value = read(query(key)) { return value }

		let legacy = query(key, dataProtection: false)
		guard let value = read(legacy) else { return nil }
		// One-time move to the data protection keychain, when this build can use it.
		// Only delete the old item once the copy is safe.
		if write(value, for: key) == errSecSuccess, read(query(key)) == value {
			SecItemDelete(legacy as CFDictionary)
		}
		return value
	}

	@discardableResult
	private func write(_ value: String, for key: String, dataProtection: Bool = true) -> OSStatus {
		SecItemDelete(query(key, dataProtection: dataProtection) as CFDictionary)

		var add = query(key, dataProtection: dataProtection)
		add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
		add[kSecValueData as String] = Data(value.utf8)
		return SecItemAdd(add as CFDictionary, nil)
	}

	func remove(_ key: String) {
		if memory != nil {
			memory?[key] = nil
			return
		}
		SecItemDelete(query(key) as CFDictionary)
		// Also the old keychain, or the next get() would migrate the value right back.
		SecItemDelete(query(key, dataProtection: false) as CFDictionary)
	}

	private func read(_ base: [String: Any]) -> String? {
		var q = base
		q[kSecReturnData as String] = true
		q[kSecMatchLimit as String] = kSecMatchLimitOne

		var item: CFTypeRef?
		guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
			let data = item as? Data
		else { return nil }
		return String(data: data, encoding: .utf8)
	}
}
