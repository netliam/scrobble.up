import AppKit
import Testing
@testable import scrobble_up

@MainActor
struct ArtworkManagerTests {
	@Test func largeArtworkIsDownscaledBeforeCaching() async throws {
		let bitmap = try #require(
			NSBitmapImageRep(
				bitmapDataPlanes: nil, pixelsWide: 3000, pixelsHigh: 3000, bitsPerSample: 8,
				samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
				bytesPerRow: 0, bitsPerPixel: 0))
		let big = NSImage(size: NSSize(width: 3000, height: 3000))
		big.addRepresentation(bitmap)

		await ArtworkManager.shared.cacheArtwork(big, artist: "Test Artist", track: "Huge Cover", album: nil)

		let cached = try #require(
			ArtworkManager.shared.getCachedArtwork(artist: "Test Artist", track: "Huge Cover"))
		let rep = try #require(cached.representations.first)
		#expect(max(rep.pixelsWide, rep.pixelsHigh) == 600)
	}

	@Test func artworkSurvivesMemoryCacheClear() async throws {
		let bitmap = try #require(
			NSBitmapImageRep(
				bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8,
				samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
				bytesPerRow: 0, bitsPerPixel: 0))
		let image = NSImage(size: NSSize(width: 64, height: 64))
		image.addRepresentation(bitmap)
		let manager = ArtworkManager.shared

		await manager.cacheArtwork(image, artist: "Disk Artist", track: "Disk Track", album: nil)
		try await Task.sleep(for: .milliseconds(500))  // the disk write runs in the background
		manager.clearMemoryCache()

		#expect(manager.getCachedArtwork(artist: "Disk Artist", track: "Disk Track") != nil)
		manager.clearCache()
		#expect(manager.getCachedArtwork(artist: "Disk Artist", track: "Disk Track") == nil)
	}

	@Test func cachingPostsTheCacheKey() async {
		var postedKeys: [String] = []
		let observer = NotificationCenter.default.addObserver(
			forName: .artworkCached, object: nil, queue: nil
		) { postedKeys.append($0.object as? String ?? "") }
		defer { NotificationCenter.default.removeObserver(observer) }

		await ArtworkManager.shared.cacheArtwork(
			NSImage(size: NSSize(width: 8, height: 8)), artist: "Note Artist", track: "Note Track",
			album: "Note Album")

		#expect(postedKeys == ["note artist|note track|note album"])
	}
}
