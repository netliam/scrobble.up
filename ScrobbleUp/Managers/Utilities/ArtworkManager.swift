import AppKit
import CryptoKit
import Foundation
import os.lock

extension Notification.Name {
	/// Posted on the main thread when a cover is saved; `object` is the cache key.
	static let artworkCached = Notification.Name("ArtworkManager.artworkCached")
}

final class ArtworkManager: @unchecked Sendable {

	// MARK: - Singleton

	static let shared = ArtworkManager()

	// MARK: - Cache Configuration

	private static let imageCacheSizeLimit = 20 * 1024 * 1024
	private static let imageCacheCountLimit = 100
	private static let urlCacheCountLimit = 150
	// MusicBrainz allows 1 request/s, so several lookups queue; 10s timed most of them out.
	private static let artworkFetchTimeout: TimeInterval = 30.0
	// A miss can be a timeout or a network blip, so retry after a while instead of never.
	private static let notFoundRetryInterval: TimeInterval = 5 * 60
	// Full-size player artwork (~3000px) alone exceeded the cache limit and evicted everything.
	private static let maxCachedPixelSize: CGFloat = 600
	private static let imageLoadTimeout: TimeInterval = 5.0

	// MARK: - Properties

	@MainActor
	private let imageCache = NSCache<NSString, NSImage>()
	@MainActor
	private let urlCache = NSCache<NSString, NSURL>()

	nonisolated(unsafe) private var notFoundCache: [String: Date] = [:]
	private let notFoundLock = OSAllocatedUnfairLock<Void>(initialState: ())

	nonisolated(unsafe) private var keyToHashMap: [String: String] = [:]
	private let hashMapLock = OSAllocatedUnfairLock<Void>(initialState: ())

	private init() {
		MainActor.assumeIsolated {
			imageCache.totalCostLimit = Self.imageCacheSizeLimit
			imageCache.countLimit = Self.imageCacheCountLimit
			urlCache.countLimit = Self.urlCacheCountLimit
		}
	}

	// MARK: - Public Methods

	@MainActor
	func getCachedArtwork(artist: String, track: String, album: String? = nil) -> NSImage? {
		getCachedArtwork(forKey: CacheHelpers.makeCacheKey(artist: artist, track: track, album: album))
	}

	@MainActor
	func getCachedArtwork(forKey cacheKey: String) -> NSImage? {
		let imageHash = hashMapLock.withLock {
			keyToHashMap[cacheKey]
		}

		if let hash = imageHash, let image = imageCache.object(forKey: hash as NSString) {
			return image
		}

		return imageCache.object(forKey: cacheKey as NSString) ?? loadFromDisk(cacheKey)
	}

	func fetchArtwork(artist: String, track: String, album: String? = nil) async -> NSImage? {
		let cacheKey = CacheHelpers.makeCacheKey(artist: artist, track: track, album: album)

		let existingHash = hashMapLock.withLock {
			keyToHashMap[cacheKey]
		}

		if let hash = existingHash,
			let cachedImage = getCachedImage(forKey: hash)
		{
			return cachedImage
		}

		if let cachedImage = getCachedImage(forKey: cacheKey) ?? loadFromDisk(cacheKey) {
			return cachedImage
		}

		if let cachedURL = getCachedURL(forKey: cacheKey),
			let image = await loadNSImage(from: cachedURL)
		{
			cacheImageWithHash(image, for: cacheKey)
			return image
		}

		// Only gates the online lookup: a cover cached after a failed lookup must still show.
		let isNotFound = notFoundLock.withLock {
			notFoundCache[cacheKey].map { Date().timeIntervalSince($0) < Self.notFoundRetryInterval }
				?? false
		}
		if isNotFound {
			return nil
		}

		// Without a personal API key Last.fm can't answer, so go straight to MusicBrainz.
		let artworkSource =
			await LastFmManager.shared.apiKey == nil
			? .musicBrainz : UserDefaults.standard.get(\.artworkSource)

		let artworkURL = await withTimeout(seconds: Self.artworkFetchTimeout) {
			await self.fetchArtworkURL(
				artist: artist,
				track: track,
				album: album,
				source: artworkSource
			)
		}

		guard let artworkURL = artworkURL else {
			_ = notFoundLock.withLock {
				notFoundCache[cacheKey] = Date()
			}
			return nil
		}

		cacheURL(artworkURL, forKey: cacheKey)

		guard let image = await loadNSImage(from: artworkURL) else {
			return nil
		}

		cacheImageWithHash(image, for: cacheKey)

		return image
	}

	@MainActor
	func clearCache() {
		clearMemoryCache()
		try? FileManager.default.removeItem(at: Self.diskCacheDirectory)
	}

	@MainActor
	func clearMemoryCache() {
		imageCache.removeAllObjects()
		urlCache.removeAllObjects()
		notFoundLock.withLock {
			notFoundCache.removeAll()
		}
		hashMapLock.withLock {
			keyToHashMap.removeAll()
		}
	}

	func cacheArtwork(_ image: NSImage, artist: String, track: String, album: String?) async {
		let cacheKey = CacheHelpers.makeCacheKey(artist: artist, track: track, album: album)
		cacheImageWithHash(image, for: cacheKey)
	}

	@MainActor
	func placeholder() -> NSImage {
		let size = NSSize(width: 64, height: 64)
		let image = NSImage(size: size)
		image.lockFocus()
		NSColor(calibratedRed: 0.2, green: 0.25, blue: 0.5, alpha: 1).setFill()
		NSRect(origin: .zero, size: size).fill()
		let attrs: [NSAttributedString.Key: Any] = [
			.font: NSFont.systemFont(ofSize: 24, weight: .bold),
			.foregroundColor: NSColor.white.withAlphaComponent(0.8),
		]
		let str = NSAttributedString(string: "♪", attributes: attrs)
		str.draw(at: NSPoint(x: 22, y: 16))
		image.unlockFocus()
		return image
	}

	// MARK: - Private Methods

	private func fetchArtworkURL(
		artist: String,
		track: String,
		album: String?,
		source: ArtworkSource
	) async -> URL? {
		async let primaryURL = fetchFromSource(
			source: source, artist: artist, track: track, album: album)

		if let album = album, !album.isEmpty {
			let fallbackSource: ArtworkSource = source == .lastFm ? .musicBrainz : .lastFm
			async let fallbackURL = fetchFromSource(
				source: fallbackSource, artist: artist, track: track, album: album)

			let primary = await primaryURL
			if let primary = primary {
				return primary
			}
			return await fallbackURL
		} else {
			return await primaryURL
		}
	}

	private func fetchFromSource(
		source: ArtworkSource,
		artist: String,
		track: String,
		album: String?
	) async -> URL? {
		switch source {
		case .lastFm:
			return await LastFmManager.shared.fetchArtworkURL(
				artist: artist,
				track: track,
				album: album
			)
		case .musicBrainz:
			return await ListenBrainzManager.shared.artwork.fetchArtworkURL(
				artist: artist,
				track: track,
				album: album
			)
		}
	}

	private func loadNSImage(from url: URL) async -> NSImage? {
		do {
			try Task.checkCancellation()

			var request = URLRequest(url: url)
			request.timeoutInterval = Self.imageLoadTimeout

			let (data, _) = try await URLSession.shared.data(for: request)
			try Task.checkCancellation()

			return await MainActor.run {
				NSImage(data: data)
			}
		} catch is CancellationError {
			return nil
		} catch {
			let nsError = error as NSError
			if nsError.domain != NSURLErrorDomain || nsError.code != NSURLErrorCancelled {
				print("Image load error: \(error)")
			}
			return nil
		}
	}

	private func withTimeout<T>(seconds: TimeInterval, operation: @escaping () async -> T?) async
		-> T?
	{
		await withTaskGroup(of: T?.self) { group in
			group.addTask {
				await operation()
			}

			group.addTask {
				try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
				return nil
			}

			if let result = await group.next() {
				group.cancelAll()
				return result
			}
			return nil
		}
	}

	// MARK: - Hash-based Deduplication

	@MainActor
	private func cacheImageWithHash(_ image: NSImage, for cacheKey: String, saveToDisk: Bool = true) {
		let image = Self.downscaled(image)
		if saveToDisk { writeToDisk(image, for: cacheKey) }
		_ = notFoundLock.withLock { notFoundCache.removeValue(forKey: cacheKey) }
		defer { NotificationCenter.default.post(name: .artworkCached, object: cacheKey) }
		guard let tiffData = image.tiffRepresentation else {
			let cost = Int(image.size.width * image.size.height * 4)
			imageCache.setObject(image, forKey: cacheKey as NSString, cost: cost)
			return
		}

		let hash = SHA256.hash(data: tiffData)
		let hashString = hash.compactMap { String(format: "%02x", $0) }.joined()

		if imageCache.object(forKey: hashString as NSString) == nil {
			let cost = Int(image.size.width * image.size.height * 4)
			imageCache.setObject(image, forKey: hashString as NSString, cost: cost)
		}

		hashMapLock.withLock {
			keyToHashMap[cacheKey] = hashString
		}
	}

	@MainActor
	private static func downscaled(_ image: NSImage) -> NSImage {
		guard let rep = image.representations.first,
			max(rep.pixelsWide, rep.pixelsHigh) > Int(maxCachedPixelSize)
		else { return image }
		let scale = maxCachedPixelSize / CGFloat(max(rep.pixelsWide, rep.pixelsHigh))
		let size = NSSize(
			width: (CGFloat(rep.pixelsWide) * scale).rounded(),
			height: (CGFloat(rep.pixelsHigh) * scale).rounded())
		guard
			let bitmap = NSBitmapImageRep(
				bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
				bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
				colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
		else { return image }
		NSGraphicsContext.saveGraphicsState()
		NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
		image.draw(in: NSRect(origin: .zero, size: size))
		NSGraphicsContext.restoreGraphicsState()
		let result = NSImage(size: size)
		result.addRepresentation(bitmap)
		return result
	}

	// MARK: - Disk Cache

	// shortcut: no size cap; ~50 KB per cover and macOS may purge Caches. Add LRU trimming if it grows large.
	static let diskCacheDirectory = FileManager.default
		.urls(for: .cachesDirectory, in: .userDomainMask)[0]
		.appendingPathComponent("Artwork", isDirectory: true)

	private static func diskURL(for cacheKey: String) -> URL {
		let name = SHA256.hash(data: Data(cacheKey.utf8)).map { String(format: "%02x", $0) }.joined()
		return diskCacheDirectory.appendingPathComponent(name).appendingPathExtension("jpg")
	}

	@MainActor
	private func writeToDisk(_ image: NSImage, for cacheKey: String) {
		guard let tiff = image.tiffRepresentation,
			let jpeg = NSBitmapImageRep(data: tiff)?.representation(
				using: .jpeg, properties: [.compressionFactor: 0.85])
		else { return }
		let url = Self.diskURL(for: cacheKey)
		Task.detached(priority: .utility) {
			try? FileManager.default.createDirectory(
				at: Self.diskCacheDirectory, withIntermediateDirectories: true)
			try? jpeg.write(to: url, options: .atomic)
		}
	}

	/// Loads a cover saved by an earlier launch and puts it back in the memory cache.
	@MainActor
	private func loadFromDisk(_ cacheKey: String) -> NSImage? {
		guard let image = NSImage(contentsOf: Self.diskURL(for: cacheKey)) else { return nil }
		cacheImageWithHash(image, for: cacheKey, saveToDisk: false)
		return image
	}

	// MARK: - Cache Helpers

	@MainActor
	private func getCachedImage(forKey key: String) -> NSImage? {
		return imageCache.object(forKey: key as NSString)
	}

	@MainActor
	private func getCachedURL(forKey key: String) -> URL? {
		return urlCache.object(forKey: key as NSString) as URL?
	}

	@MainActor
	private func cacheURL(_ url: URL, forKey key: String) {
		urlCache.setObject(url as NSURL, forKey: key as NSString)
	}
}
