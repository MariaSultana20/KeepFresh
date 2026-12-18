import SwiftData

/// How a SwiftData repository writes its changes. Production uses
/// `ModelContext.save()`; tests pass one that fails, to check that a failed
/// save leaves nothing behind.
typealias ModelContextSaver = @MainActor (ModelContext) throws -> Void

extension ModelContext {

    /// The production saver.
    static let defaultSaver: ModelContextSaver = { try $0.save() }

    /// Saves, or undoes every unsaved change if the save fails.
    ///
    /// All the SwiftData repositories share the app's one `mainContext`.
    /// Without the rollback, a failed insert or delete stays pending in it
    /// and the next successful save by *any* repository writes it anyway,
    /// after the user was told it failed. `rollback()` drops every pending
    /// change, not just this repository's; that's right here because each
    /// repository saves straight after changing the context.
    @MainActor
    func saveOrRollBack(using saver: ModelContextSaver = ModelContext.defaultSaver) throws {
        do {
            try saver(self)
        } catch {
            rollback()
            throw error
        }
    }
}
