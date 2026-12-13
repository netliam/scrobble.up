import AppKit
import Testing
@testable import scrobble_up

// Serialized: the tests share the real cover folder and one clears it.
@MainActor @Suite(.serialized)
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

	@Test func artworkIsReadBackFromDisk() async throws {
		let bitmap = try #require(
			NSBitmapImageRep(
				bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8,
				samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
				bytesPerRow: 0, bitsPerPixel: 0))
		let image = NSImage(size: NSSize(width: 64, height: 64))
		image.addRepresentation(bitmap)
		let manager = ArtworkManager.shared

		await manager.cacheArtwork(image, artist: "Disk Artist", track: "Disk Track", album: nil)
		#expect(manager.hasCachedArtwork(artist: "Disk Artist", track: "Disk Track", album: nil))

		#expect(manager.getCachedArtwork(artist: "Disk Artist", track: "Disk Track") != nil)
		manager.clearCache()
		#expect(manager.getCachedArtwork(artist: "Disk Artist", track: "Disk Track") == nil)
	}

	@Test func cachingPostsTheCacheKey() async throws {
		var postedKeys: [String] = []
		let observer = NotificationCenter.default.addObserver(
			forName: .artworkCached, object: nil, queue: nil
		) { postedKeys.append($0.object as? String ?? "") }
		defer { NotificationCenter.default.removeObserver(observer) }

		let bitmap = try #require(
			NSBitmapImageRep(
				bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8,
				samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
				bytesPerRow: 0, bitsPerPixel: 0))
		let image = NSImage(size: NSSize(width: 8, height: 8))
		image.addRepresentation(bitmap)
		await ArtworkManager.shared.cacheArtwork(
			image, artist: "Note Artist", track: "Note Track", album: "Note Album")

		#expect(postedKeys == ["note artist|note track|note album"])
	}
}
