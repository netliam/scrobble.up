//
//  RateLimiter.swift
//  scrobble.up
//

import Foundation

/// Spaces out requests to one service. Callers are served in the order they arrive.
actor RateLimiter {
	/// MusicBrainz answers 503 above 1 request/s.
	static let musicBrainz = RateLimiter(minimumInterval: .seconds(1))
	/// Last.fm's terms allow 5 requests/s.
	static let lastFm = RateLimiter(minimumInterval: .milliseconds(200))
	/// The ListenBrainz Labs API has no published limit, so stay gentle.
	static let listenBrainz = RateLimiter(minimumInterval: .milliseconds(500))

	private let minimumInterval: Duration
	private var nextSlot: ContinuousClock.Instant?

	init(minimumInterval: Duration) {
		self.minimumInterval = minimumInterval
	}

	/// Waits for this caller's turn.
	func waitIfNeeded() async {
		let now = ContinuousClock.now
		let slot = max(now, nextSlot ?? now)
		// Claim the slot before sleeping: the actor is reentrant, so callers that arrive
		// while this one sleeps must queue behind it instead of all waking together.
		nextSlot = slot + minimumInterval
		if slot > now { try? await Task.sleep(until: slot, clock: .continuous) }
	}
}
