import Foundation
import SwiftData

/// The live schema. The `@Model` classes are declared in
/// `extension SchemaV2` next to their repositories (`ItemEntity.swift`,
/// `ItemEventEntity.swift`, `ShoppingListRepository.swift`), and the
/// typealiases below keep the rest of the app using the plain names.
///
/// V2 drops `ItemEntity.notificationIdentifiers`, which was always written
/// empty once reminders came from `ReminderPlanner`.
enum SchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        [ItemEntity.self, ItemEventEntity.self, ShoppingListItemEntity.self]
    }
}

typealias ItemEntity = SchemaV2.ItemEntity
typealias ItemEventEntity = SchemaV2.ItemEventEntity
typealias ShoppingListItemEntity = SchemaV2.ShoppingListItemEntity

/// Every store version the app can open, oldest first, and how to move
/// between them.
///
/// To change the models in a later release:
/// 1. Copy `SchemaV2` and its three classes into a frozen `SchemaV2` enum
///    of their own (as `SchemaV1` is), so the old shape stays known.
/// 2. Make the live models `SchemaV3`, and point the typealiases at it.
/// 3. Add `SchemaV3` to `schemas` and a stage from V2: `.lightweight` for
///    added optional fields, removed fields and renames with
///    `@Attribute(originalName:)`; `.custom` when data must be rewritten.
/// 4. Add a test to `SchemaMigrationTests` that opens a V2 store.
enum KeepFreshMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self, SchemaV2.self]
    }

    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)]
    }
}

/// Opens the app's SwiftData store. The one place that knows the schema
/// and migration plan, used by `AppDelegate` and the tests.
enum PersistentStore {

    /// The live schema.
    static let schema = Schema(versionedSchema: SchemaV2.self)

    /// Where `makeContainer()` keeps the store when given no `url`.
    static var defaultStoreURL: URL { ModelConfiguration(schema: schema).url }

    /// The on-disk store. With no `url` this is SwiftData's default
    /// location (`Application Support/default.store`), where every earlier
    /// build kept its data: changing it would make existing installs start
    /// empty.
    static func makeContainer(url: URL? = nil) throws -> ModelContainer {
        let configuration = url.map { ModelConfiguration(schema: schema, url: $0) }
            ?? ModelConfiguration(schema: schema)
        return try ModelContainer(
            for: schema, migrationPlan: KeepFreshMigrationPlan.self, configurations: configuration
        )
    }

    /// A store that lives only in memory (tests, previews).
    static func makeInMemoryContainer() throws -> ModelContainer {
        try ModelContainer(
            for: schema, migrationPlan: KeepFreshMigrationPlan.self,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        )
    }
}
