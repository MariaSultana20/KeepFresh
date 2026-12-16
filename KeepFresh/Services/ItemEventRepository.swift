import Foundation

/// Stores the Used / Thrown Away history. Kept apart from `ItemRepository`
/// because history outlives items: Delete All Items keeps it.
protocol ItemEventRepository {
    func record(_ event: ItemEvent) async throws
    /// Newest first. Pass an interval to limit to events inside it.
    func events(in interval: DateInterval?) async throws -> [ItemEvent]
    /// No-ops if the id doesn't exist.
    func delete(id: UUID) async throws
    func deleteAll() async throws
}

extension ItemEventRepository {
    func allEvents() async throws -> [ItemEvent] {
        try await events(in: nil)
    }
}

/// In-memory `ItemEventRepository` for tests, previews and demo mode.
actor InMemoryItemEventRepository: ItemEventRepository {

    private var eventsByID: [UUID: ItemEvent]
    /// Set to make the next write throw, to test failure handling.
    var recordError: Error?

    init(seedEvents: [ItemEvent] = []) {
        eventsByID = Dictionary(uniqueKeysWithValues: seedEvents.map { ($0.id, $0) })
    }

    func setRecordError(_ error: Error?) {
        recordError = error
    }

    func record(_ event: ItemEvent) async throws {
        if let recordError { throw recordError }
        eventsByID[event.id] = event
    }

    func events(in interval: DateInterval?) async throws -> [ItemEvent] {
        eventsByID.values
            .filter { interval?.contains($0.date) ?? true }
            .sorted { $0.date > $1.date }
    }

    func delete(id: UUID) async throws {
        eventsByID.removeValue(forKey: id)
    }

    func deleteAll() async throws {
        eventsByID.removeAll()
    }
}
