import CoreData
import Foundation
import Testing
@testable import scrobble_up

struct PruneLogsTests {
	private func makeContext() throws -> NSManagedObjectContext {
		let container = NSPersistentContainer(name: "Test", managedObjectModel: CoreDataStack.model)
		let description = NSPersistentStoreDescription()
		description.type = NSInMemoryStoreType
		container.persistentStoreDescriptions = [description]
		var loadError: Error?
		container.loadPersistentStores { _, error in loadError = error }
		if let loadError { throw loadError }
		return container.viewContext
	}

	private func add(_ title: String, at date: Date, failed: Bool = false, to context: NSManagedObjectContext) {
		let entry = LogEntry(context: context)
		entry.id = UUID()
		entry.date = date
		entry.title = title
		entry.artist = "Artist"
		entry.source = "test"
		entry.nowPlayingSent = false
		entry.nowPlayingFailed = false
		entry.scrobbled = !failed
		entry.scrobbleFailed = failed
		entry.lastFmPending = failed
	}

	@Test func keepsFailedScrobblesTheRetryCanStillSend() throws {
		let context = try makeContext()
		let now = Date()
		add("unsent", at: now.addingTimeInterval(-3 * 24 * 3600), failed: true, to: context)
		add("too old to retry", at: now.addingTimeInterval(-20 * 24 * 3600), failed: true, to: context)
		add("old play", at: now.addingTimeInterval(-2 * 24 * 3600), to: context)
		for minute in 0..<100 {
			add("recent \(minute)", at: now.addingTimeInterval(-Double(minute) * 60), to: context)
		}
		try context.save()

		CoreDataStack.pruneLogs(in: context)

		let titles = Set(LogEntry.fetchRecent(context: context, limit: 500).map(\.title))
		#expect(titles.count == 101)
		#expect(titles.contains("unsent"))
		#expect(!titles.contains("too old to retry"))
		#expect(!titles.contains("old play"))
	}
}
