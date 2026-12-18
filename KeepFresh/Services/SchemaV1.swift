import Foundation
import SwiftData

/// The store as every build before the versioned schema wrote it (the
/// developer's iPhone, TestFlight). Frozen: **never edit these classes.**
/// SwiftData recognises a store on disk by comparing it with each listed
/// schema, so a change here would make those stores "unknown" and fail to
/// open. Data only; the app maps to and from the live models in
/// `SchemaV2`.
enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [ItemEntity.self, ItemEventEntity.self, ShoppingListItemEntity.self]
    }

    @Model
    final class ItemEntity {
        @Attribute(.unique) var id: UUID
        var name: String
        var category: String
        var quantity: Double
        var unitRawValue: String
        var purchaseDate: Date?
        var expiryDate: Date
        var note: String?
        var reminderDaysBefore: Int
        var notificationIdentifiers: [String]
        @Attribute(.externalStorage) var imageData: Data?
        var hasUserPhoto: Bool?
        var openedAt: Date?
        var openedShelfLifeDays: Int?
        var reminderSnoozedUntil: Date?
        var createdAt: Date
        var updatedAt: Date

        init(
            id: UUID, name: String, category: String, quantity: Double, unitRawValue: String,
            purchaseDate: Date?, expiryDate: Date, note: String?, reminderDaysBefore: Int,
            notificationIdentifiers: [String], imageData: Data?, hasUserPhoto: Bool?,
            openedAt: Date?, openedShelfLifeDays: Int?, reminderSnoozedUntil: Date?,
            createdAt: Date, updatedAt: Date
        ) {
            self.id = id
            self.name = name
            self.category = category
            self.quantity = quantity
            self.unitRawValue = unitRawValue
            self.purchaseDate = purchaseDate
            self.expiryDate = expiryDate
            self.note = note
            self.reminderDaysBefore = reminderDaysBefore
            self.notificationIdentifiers = notificationIdentifiers
            self.imageData = imageData
            self.hasUserPhoto = hasUserPhoto
            self.openedAt = openedAt
            self.openedShelfLifeDays = openedShelfLifeDays
            self.reminderSnoozedUntil = reminderSnoozedUntil
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }

    @Model
    final class ItemEventEntity {
        @Attribute(.unique) var id: UUID
        var itemID: UUID
        var itemName: String
        var category: String
        var quantity: Double
        var unitRawValue: String
        var kindRawValue: String
        var date: Date
        var statusRawValue: String
        var daysFromExpiry: Int

        init(
            id: UUID, itemID: UUID, itemName: String, category: String, quantity: Double,
            unitRawValue: String, kindRawValue: String, date: Date, statusRawValue: String, daysFromExpiry: Int
        ) {
            self.id = id
            self.itemID = itemID
            self.itemName = itemName
            self.category = category
            self.quantity = quantity
            self.unitRawValue = unitRawValue
            self.kindRawValue = kindRawValue
            self.date = date
            self.statusRawValue = statusRawValue
            self.daysFromExpiry = daysFromExpiry
        }
    }

    @Model
    final class ShoppingListItemEntity {
        @Attribute(.unique) var id: UUID
        var name: String
        var nameKey: String
        var category: String?
        var quantity: Double?
        var unitRawValue: String?
        var isChecked: Bool
        var createdAt: Date
        var checkedAt: Date?

        init(
            id: UUID, name: String, nameKey: String, category: String?, quantity: Double?,
            unitRawValue: String?, isChecked: Bool, createdAt: Date, checkedAt: Date?
        ) {
            self.id = id
            self.name = name
            self.nameKey = nameKey
            self.category = category
            self.quantity = quantity
            self.unitRawValue = unitRawValue
            self.isChecked = isChecked
            self.createdAt = createdAt
            self.checkedAt = checkedAt
        }
    }
}
