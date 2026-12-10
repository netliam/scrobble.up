import AppKit
import CoreData
import Foundation

final class CoreDataStack {
	static let shared = CoreDataStack()
	let container: NSPersistentContainer

	/// One shared model: Core Data warns when two models both claim the LogEntry class.
	static let model: NSManagedObjectModel = {
		let model = NSManagedObjectModel()
		let entity = NSEntityDescription()
		entity.name = "LogEntry"
		entity.managedObjectClassName = NSStringFromClass(LogEntry.self)

		func attr(
			_ n: String, _ t: NSAttributeType, optional: Bool = false, defaultValue: Any? = nil
		)
			-> NSAttributeDescription
		{
			let a = NSAttributeDescription()
			a.name = n
			a.attributeType = t
			a.isOptional = optional
			if let defaultValue { a.defaultValue = defaultValue }
			return a
		}

		entity.properties = [
			attr("id", .UUIDAttributeType),
			attr("date", .dateAttributeType),
			attr("scrobbledAt", .dateAttributeType, optional: true),
			attr("title", .stringAttributeType),
			attr("artist", .stringAttributeType),
			attr("album", .stringAttributeType, optional: true),
			attr("source", .stringAttributeType),
			attr("duration", .integer32AttributeType, optional: true),

			attr("nowPlayingSent", .booleanAttributeType),
			attr("nowPlayingFailed", .booleanAttributeType),
			attr("scrobbled", .booleanAttributeType),
			attr("scrobbleFailed", .booleanAttributeType),
			attr("errorMessage", .stringAttributeType, optional: true),
			attr("lastFmPending", .booleanAttributeType, defaultValue: false),
			attr("listenBrainzPending", .booleanAttributeType, defaultValue: false),
		]
		model.entities = [entity]
		return model
	}()

	private init() {
		container = NSPersistentContainer(name: "scrobble.up", managedObjectModel: Self.model)

		let appSup = FileManager.default.urls(
			for: .applicationSupportDirectory, in: .userDomainMask
		)
		.first!
		let dir = appSup.appendingPathComponent("scrobble.up", isDirectory: true)
		try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
		let url = dir.appendingPathComponent("Scrobble.sqlite")

		let desc = NSPersistentStoreDescription(url: url)

		// Try lightweight migration first
		desc.setOption(true as NSNumber, forKey: NSMigratePersistentStoresAutomaticallyOption)
		desc.setOption(true as NSNumber, forKey: NSInferMappingModelAutomaticallyOption)

		container.persistentStoreDescriptions = [desc]

		container.loadPersistentStores { [weak self] _, error in
			if let error = error {
				// Keep the old store beside the new one so its history can still be recovered.
				print("Core Data failed to load, starting a new store: \(error)")
				self?.moveAsideAndRecreateStore(at: url)
			} else {
				guard let self else { return }
				Self.pruneLogs(in: self.container.viewContext)
			}
		}
		container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
	}

	private func moveAsideAndRecreateStore(at url: URL) {
		let stamp = Int(Date().timeIntervalSince1970)
		for suffix in ["", "-wal", "-shm"] {
			try? FileManager.default.moveItem(
				atPath: url.path + suffix,
				toPath: url.deletingPathExtension().path + "-broken-\(stamp).sqlite" + suffix)
		}

		// Reload persistent stores
		container.loadPersistentStores { _, error in
			if let error = error {
				fatalError("Core Data failed to recreate store: \(error)")
			}
			print("Core Data store recreated successfully")
		}
	}

	/// Keeps the newest `keepCount` plays. Unsent scrobbles the retry can still send are kept
	/// too, however old the rest of the log is.
	static func pruneLogs(in context: NSManagedObjectContext, keepCount: Int = 100) {
		let request = NSFetchRequest<LogEntry>(entityName: "LogEntry")
		request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false)]
		request.fetchOffset = keepCount
		request.predicate = NSPredicate(
			format: "NOT ((lastFmPending == YES OR listenBrainzPending == YES) AND date > %@)",
			LogEntry.retryCutoff() as NSDate)

		do {
			let older = try context.fetch(request)
			guard !older.isEmpty else { return }

			for entry in older {
				context.delete(entry)
			}

			try context.save()
		} catch {
			print("Failed to prune logs: \(error)")
		}
	}
}
