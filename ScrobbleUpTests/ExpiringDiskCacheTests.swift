import Foundation
import Testing
@testable import scrobble_up

struct ExpiringDiskCacheTests {
	private let folder = FileManager.default.temporaryDirectory
		.appending(path: "ExpiringDiskCacheTests-\(UUID().uuidString)")

	@Test func valuesSurviveAReload() {
		let cache = ExpiringDiskCache<[String]>(name: "Test", lifetime: 60, directory: folder)
		cache.set(["Alvvays", "Beach House"], for: "artist")

		let reloaded = ExpiringDiskCache<[String]>(name: "Test", lifetime: 60, directory: folder)
		#expect(reloaded["artist"] == ["Alvvays", "Beach House"])
		#expect(reloaded["other"] == nil)
	}

	@Test func expiredValuesAreGone() {
		let cache = ExpiringDiskCache<[String]>(name: "Test", lifetime: 60, directory: folder)
		cache.set(["Alvvays"], for: "artist")

		let expired = ExpiringDiskCache<[String]>(name: "Test", lifetime: -1, directory: folder)
		#expect(expired["artist"] == nil)
	}

	@Test func olderVersionsAreDeleted() throws {
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		for old in ["Similar.json", "Similar-v1.json", "SimilarOther.json"] {
			try Data("{}".utf8).write(to: folder.appending(path: old))
		}
		let cache = ExpiringDiskCache<[String]>(name: "Similar-v2", lifetime: 60, directory: folder)
		cache.set(["Alvvays"], for: "artist")

		let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
		#expect(files == ["Similar-v2.json", "SimilarOther.json"])
	}
}
