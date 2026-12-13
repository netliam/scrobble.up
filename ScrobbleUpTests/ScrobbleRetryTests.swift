import CoreData
import Foundation
import LastFM
import Testing
@testable import scrobble_up

@MainActor
struct ScrobbleRetryTests {
	/// The container must outlive the entries, or they lose their values.
	private func makeEntries(_ titles: [String]) throws -> (NSPersistentContainer, [LogEntry]) {
		let container = NSPersistentContainer(name: "Test", managedObjectModel: CoreDataStack.model)
		let description = NSPersistentStoreDescription()
		description.type = NSInMemoryStoreType
		container.persistentStoreDescriptions = [description]
		var loadError: Error?
		container.loadPersistentStores { _, error in loadError = error }
		if let loadError { throw loadError }
		return (container, titles.map { title in
			let entry = LogEntry(context: container.viewContext)
			entry.title = title
			entry.lastFmPending = true
			return entry
		})
	}

	@Test func aRejectedPlayDoesNotBlockNewerOnes() async throws {
		let (container, entries) = try makeEntries(["rejected", "older", "newer"])
		var sent: [String] = []
		await UnifiedScrobbleManager.resend(entries) { entry in
			sent.append(entry.title)
			// What submitPending does for a rejection: drop the service, keep the error.
			entry.lastFmPending = false
		}
		#expect(sent == ["rejected", "older", "newer"])
		_ = container
	}

	@Test func stopsAtThePlayStillUnsent() async throws {
		let (container, entries) = try makeEntries(["offline", "next"])
		var sent: [String] = []
		await UnifiedScrobbleManager.resend(entries) { sent.append($0.title) }
		#expect(sent == ["offline"])
		_ = container
	}

	@Test func onlyBadDataCountsAsRejected() {
		#expect(UnifiedScrobbleManager.isRejected(
			LastFMError.LastFMServiceError(.InvalidParameters, "")))
		#expect(UnifiedScrobbleManager.isRejected(
			ListenBrainzError.apiError(statusCode: 400, message: "")))
		#expect(!UnifiedScrobbleManager.isRejected(
			LastFMError.LastFMServiceError(.ServiceOffline, "")))
		#expect(!UnifiedScrobbleManager.isRejected(ListenBrainzError.rateLimited))
		#expect(!UnifiedScrobbleManager.isRejected(URLError(.notConnectedToInternet)))
	}
}
