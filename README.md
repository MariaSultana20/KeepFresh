<p align="center">
  <img src="KeepFresh/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="120" alt="KeepFresh app icon" />
</p>

<h1 align="center">KeepFresh</h1>

**An iOS app that tracks the shelf life of packaged products and reminds you before they expire.**

Built end-to-end in Swift and UIKit (with SwiftUI and Swift Charts for the statistics), with a real Firebase authentication backend, local-first persistence via SwiftData, and scheduled local notifications — architected around MVVM-C for testability and a clean separation between UI, business logic, and data.

![Platform](https://img.shields.io/badge/platform-iOS%2017%2B-lightgrey)
![Swift](https://img.shields.io/badge/Swift-5.9-orange)
![UI](https://img.shields.io/badge/UI-UIKit%20%2B%20SwiftUI%20charts-blue)
![Architecture](https://img.shields.io/badge/architecture-MVVM--C-informational)

---

## Overview

KeepFresh solves a simple, everyday problem: packaged food and household products get pushed to the back of a cupboard and forgotten until they've expired. The app lets a user log what they own — name, category, quantity, purchase date, expiry date — and get a local notification before each item goes bad, with a traffic-light status system (Good / Expiring Soon / Expired) driving the UI throughout. When something leaves the cupboard, the user marks it Used or Thrown Away, and the app shows how much they use and how much they waste.

The project is built as a portfolio-quality reference for iOS engineering practices: no storyboards, no third-party UI kits, a protocol-first service layer that swaps real implementations in behind mocks, and a growing suite of unit tests around the pieces that carry real logic (expiry-status math, repository contracts, form validation).

## Demo

<p align="center">
  <img src="docs/media/keepfresh-demo.gif" width="360" alt="KeepFresh demo: tap a day in This Week to filter what's due, open a product grouped into batches with different expiry dates, then see the progress ring and Insights charts" />
</p>

## Screenshots

> Captured deterministically from seeded in-memory fakes via `scripts/capture-screenshots.sh` — no manual setup, reproducible on any machine.

**Light & Dark Mode** — the whole UI is built on dynamic system colors, so Dark Mode comes for free:

<table>
  <tr>
    <td align="center"><sub><b>Home · Light</b></sub><br><img src="docs/media/screenshots/home-light.png" width="200" alt="Home in light mode"></td>
    <td align="center"><sub><b>Home · Dark</b></sub><br><img src="docs/media/screenshots/home-dark.png" width="200" alt="Home in dark mode"></td>
    <td align="center"><sub><b>Items · Light</b></sub><br><img src="docs/media/screenshots/items-light.png" width="200" alt="Items list in light mode"></td>
    <td align="center"><sub><b>Items · Dark</b></sub><br><img src="docs/media/screenshots/items-dark.png" width="200" alt="Items list in dark mode"></td>
  </tr>
</table>

**Key screens:**

<table>
  <tr>
    <td align="center"><sub><b>Sign In</b></sub><br><img src="docs/media/screenshots/signIn-light.png" width="170" alt="Sign in with Apple, Google, or email"></td>
    <td align="center"><sub><b>Edit Item</b></sub><br><img src="docs/media/screenshots/addItem-light.png" width="170" alt="Item editor with reminder-window validation"></td>
    <td align="center"><sub><b>Item Details</b></sub><br><img src="docs/media/screenshots/itemDetails-light.png" width="170" alt="Item details with status badge and other batches"></td>
    <td align="center"><sub><b>Notifications</b></sub><br><img src="docs/media/screenshots/notifications-light.png" width="170" alt="Scheduled expiry reminders"></td>
    <td align="center"><sub><b>Settings</b></sub><br><img src="docs/media/screenshots/profile-light.png" width="170" alt="Settings with account, reminder and default options"></td>
  </tr>
</table>

<sub>The Edit Item screen above shows the <b>reminder-window validation</b> in action — lead-time options that would fire before the purchase date are disabled, with an inline explanation.</sub>

## Features

**Know what expires**

- **Home** — A seven-day strip with a dot for each item due; tap a day to filter Up Next, tap it again to clear. Below it are stock health and a Progress card for the week, month or year.
- **Expiry Calendar** — The whole month at a glance; tap a day to see what is due.
- **Local reminders** — Scheduled on the device with `UNUserNotificationCenter`. Lead times that would fire before the purchase date are disabled, with an explanation. The Notifications tab lists everything scheduled.

**Keep track of what you have**

- **Add and edit** — Name, category, quantity and unit, purchase and expiry dates, reminder and note. Common products get a bundled picture with no network call, and you can use your own photo instead.
- **Same product, different dates** — Items with the same name are grouped in the list, and every batch keeps its own expiry date. The editor tells you when you already have a product, and offers to add to the existing batch when it matches. Use Oldest takes from the batch that expires first.
- **Items list** — Search, status filter, category filter and sort, swipe actions, and multi-select.
- **Item Details** — Status, dates, note and the product's other batches, with Buy Again to log it once more.

**See what you waste**

- **Used / Thrown Away** — From Item Details, a swipe, Home or multi-select, each with an Undo toast. Delete is kept for mistakes and records nothing.
- **Insights** — Charts of when things are thrown away, waste by category, the six-month trend and the most wasted products.
- **History** — Review and correct past records from Settings.

**Account and settings**

- **Authentication** — Sign in with Apple, Google, or email and password, all through Firebase Auth. Sessions persist across launches.
- **Settings** — Reminder time and lead time, the "expiring soon" window, item defaults and appearance.
- **Account** — Edit your name, sign out, or delete the account together with its local data.
- **Accessibility and Dark Mode** — Dynamic Type, VoiceOver labels and actions, and dynamic system colors throughout.

## Engineering highlights

The parts a reviewer is most likely to care about:

- **Protocol-first dependency injection, no singletons.** Auth, items, history, reminders, settings and product images each sit behind a protocol injected via initializer, with a production implementation *and* a fake. The entire app runs, and is tested, with zero network or disk.
- **MVVM-C with UIKit-free ViewModels.** Coordinators own all navigation; ViewModels hold presentation logic and import no UIKit, so they're unit-tested in isolation (e.g. `ItemEditorViewModel`'s validation and reminder-window math).
- **Single source of truth for domain rules.** Expiry status (Good / Expiring Soon / Expired) lives only in a pure `ExpiryStatusCalculator` that takes an injected `Date`/`Calendar`/`TimeZone` — no date logic duplicated in views, and DST/boundary cases are covered by tests.
- **Deterministic local notifications.** Reminder identifiers are derived (`expiry.<uuid>.<date>`) so an edit or delete always cancels/replaces the exact right pending request — rescheduling never leaks duplicates.
- **Considered UIKit control work.** The reminder picker is a small `UISegmentedControl` subclass (`ReselectableSegmentedControl`) that reports re-taps on the already-selected segment — the stock control swallows them — to drive a custom-value editor, alongside purchase-date-aware option disabling.
- **SwiftUI where it pays off.** Screens and navigation are UIKit; the Home statistics and Insights are SwiftUI with Swift Charts, hosted in UIKit, so all chart code lives in one framework.
- **Reproducible, seeded screenshots.** A launch-flag screenshot mode renders any screen against seeded fakes, and `scripts/capture-screenshots.sh` drives the simulator to capture the light/dark grid above — the same media that ships in this README.
- **260+ unit tests** across expiry rules, grouping and batches, statistics, history, settings, the repositories and the editor.

## Tech stack

| Layer | Choice |
|---|---|
| Language | Swift 5.9 |
| UI | UIKit, programmatic (no Storyboards/XIBs); SwiftUI + Swift Charts for Home statistics and Insights |
| Architecture | MVVM-C (Model–View–ViewModel–Coordinator — ViewModels hold presentation logic and are unit-testable in isolation; Coordinators own navigation so view controllers don't push/present each other directly) |
| Persistence | SwiftData (local-only for v1) |
| Auth | Firebase Auth + GoogleSignIn-iOS SDK (Apple / Google / email-password) |
| Notifications | `UserNotifications` (local, on-device scheduling) |
| Testing | XCTest — 260+ unit tests |
| Minimum target | iOS 17.0 |

## Architecture notes

Every cross-cutting concern is defined as a protocol and injected, not reached for as a singleton:

- `AuthServiceProtocol` → `FirebaseAuthService` (production) / `MockAuthService` (tests, previews)
- `ItemRepository` → `SwiftDataItemRepository` (production) / `InMemoryItemRepository` (tests)
- `ItemEventRepository` → the Used / Thrown Away history, with SwiftData and in-memory versions
- `SettingsStore` → user preferences, observable from several screens at once
- `ProductImageServiceProtocol` → `BundledProductImageService` (production) / `InMemoryProductImageService` (tests)
- `NotificationServiceProtocol` → `LocalNotificationService` (production) / `InMemoryNotificationService` (tests)

This keeps the ViewModel and view-controller layers free of Firebase/SwiftData imports, and means the whole app can run — and be tested — against fakes with zero network or disk dependency.

## Project structure

```
KeepFresh/
  App/          AppDelegate, SceneDelegate, AppCoordinator, AppTheme
  Features/     Auth, Home, Calendar, Insights, Items, AddItem, ItemEditor,
                ItemDetails, History, Notifications, Settings, Profile (Account)
  Models/       Item, ItemEvent, expiry rules, grouping, statistics, product catalog
  Services/     Service protocols with production and in-memory implementations
  Shared/       Reusable views (PrimaryButton, ItemRowView, EmptyStateView, Charts, ...)
  Resources/    Assets.xcassets
KeepFreshTests/ Unit tests
```

## Getting started

1. Clone the repo and open `KeepFresh.xcodeproj` in Xcode 15+.
2. **Signing** — In *Signing & Capabilities*, select your own development team (automatic signing is already configured; bundle ID is `com.maria.keepfresh`).
3. **Sign in with Apple** — Enable the *Sign in with Apple* capability on your App ID in the Apple Developer portal; the entitlement is already requested in `KeepFresh.entitlements`, but Xcode can't provision it until it's enabled on the App ID.
4. **Firebase** — Add your own `GoogleService-Info.plist` to the project root (this file is gitignored on purpose — never commit real Firebase credentials).
5. Build and run on an iOS 17+ simulator or device.

## Running tests

```
Cmd+U in Xcode
```
or
```
xcodebuild test -project KeepFresh.xcodeproj -scheme KeepFresh -destination 'platform=iOS Simulator,name=iPhone 15'
```

## Roadmap

- Persisted notification history (read/unread, clear history)
- Optional Firestore/Storage sync for multi-device support
- TestFlight release

## Author

Built by [Maria Sultana](https://github.com/MariaSultana20).
