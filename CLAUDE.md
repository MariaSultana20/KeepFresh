# KeepFresh — Agent Guide

iOS expiry tracker: users log packaged products and get a local notification before each expires. Read this file first, then `progress.md` (running session log), `docs/STATUS.md` (where things stand + next tasks) and `docs/DECISIONS.md` (locked product/tech decisions).

## Progress log (required, every task)
- **Before** starting any user request: read `progress.md` (repo root) for current state and recent work.
- **After** finishing it: append a dated entry under `## Log` (what changed, files/commits, anything left open or next), and refresh the "Current state" snapshot if it changed.
- Keep entries short. Don't commit `progress.md` unless asked.

## Role & working style
- Act as a senior iOS engineer (10+ yrs, shipped App Store apps). Follow Apple HIG and platform best practices.
- Plan first: break work into small sub-tasks, execute one at a time, **one isolated commit per sub-task**. Prefer targeted fixes over rewrites.
- After each commit give a short, plain-language technical summary (what changed, why, how to verify). Briefly explain domain-specific terms the first time they appear (e.g. "diffable data source = ...").
- Push back on assumptions in a proposed solution when warranted; build up from first principles.
- Never commit unless asked or the task plan explicitly includes it. Commit style: Conventional Commits (`feat:`, `fix:`, `refactor:`, `test:`, `docs:`, `chore:`, `polish:`), imperative subject, body explains *why*.

## Stack
- Swift 5, UIKit **100% programmatic** (no SwiftUI, storyboards, XIBs), iOS 17+, iPhone only (`TARGETED_DEVICE_FAMILY = 1`).
- Architecture: **MVVM-C** — Coordinators own all navigation/presentation; ViewControllers render state and forward intents; ViewModels (UIKit-free) hold presentation logic.
- Persistence: SwiftData, local-only for v1. No sign-in and no third-party SDKs in 1.0 (the auth code lives on branch `feat/accounts` for 1.1; see `docs/DECISIONS.md` #2). Notifications: `UNUserNotificationCenter` local only.
- Bundle ID `com.maria.keepfresh`; tests target `KeepFreshTests` (XCTest).

## Layout
```
KeepFresh/
  App/        AppDelegate, SceneDelegate, AppCoordinator, AppTheme (design tokens)
  Features/   Home, Items, AddItem, ItemEditor, ItemDetails, Notifications (Upcoming Reminders, in Settings), Shopping, Settings, History, Insights, Calendar
  Models/     Item, ExpiryStatus, ExpiryStatusCalculator, CategoryIcon
  Services/   *Protocol + production impl + in-memory/mock fake for each seam
  Shared/     Reusable views (PrimaryButton, ItemRowView, EmptyStateView, ...)
  Resources/  Assets.xcassets
KeepFreshTests/
```

## Conventions (follow these)
- Every cross-cutting service is a protocol injected via initializer — no singletons in feature code. Seams: `ItemRepository` (SwiftData / InMemory), `NotificationServiceProtocol` (Local / InMemory). New logic ships with a fake + unit tests.
- Expiry status rules live **only** in `ExpiryStatusCalculator` (pure; takes `Date`, `Calendar`, `TimeZone`). Expired = before today; Expiring soon = today…+N days; Good = >N days, where N comes from the `ExpiryPolicy` passed in (default 7, user-set in Settings). Never duplicate these in views.
- Colors/fonts/metrics come from `AppTheme` (dynamic system colors → Dark Mode works). No hardcoded hex.
- Async work: `async throws`, UI types `@MainActor`, bridge UIKit actions with `Task`. Don't swallow errors with `try?` on user-visible paths — surface them.
- Form screens reuse `KeyboardAvoidingScrollHelper`; don't copy keyboard-handling code.
- Notification identifiers are deterministic (`expiry.<itemUUID>.<expiryISODate>`); edit/delete must cancel/replace them.
- Unit-test pure logic and ViewModels; keep ViewModels free of UIKit imports.

## Skills & Xcode tooling
- Use the available skills whenever they apply to the work at hand, before writing or reviewing code in their domain:
  - `swift-concurrency-pro` — reviewing/writing any `async`/`await`, actors, or `@MainActor` code.
  - `swift-testing-pro` — writing or reviewing tests (note: this target uses XCTest today; apply the skill's modern guidance where it fits).
  - `swiftdata-pro` — touching the SwiftData persistence layer (`ItemEntity`, `SwiftDataItemRepository`, models).
  - `ios-flows` — planning a multi-step flow (onboarding, sign-in, permissions, settings) before building it; grounds the design in how real apps do it.
  - `ios-screens` — designing or building any screen/view so it feels native (navigation, lists, forms, sheets, empty states, safe areas, Dynamic Type, dark mode, 44pt targets).
  - `ios-review` — reviewing, auditing, or polishing existing UI (navigation, layout, touch targets, accessibility, missing states, permissions).
  - These iOS UI skills are framework-agnostic and apply to this app's programmatic UIKit. SwiftUI-specific skills (`swiftui-*`) do **not** apply.
- Prefer the `xcode-tools` MCP commands over shell equivalents: `DocumentationSearch` for Apple framework docs (use liberally for new/unknown APIs), `BuildProject` to build, `XcodeRefreshCodeIssuesInFile` for fast diagnostics, `RunCodeSnippet` to try ideas.

## Build & test
- Open `KeepFresh.xcodeproj`, scheme `KeepFresh` (no shared scheme is committed — if it's missing, Xcode auto-creates one; consider Product ▸ Scheme ▸ Manage Schemes ▸ Shared).
- Run tests: Cmd+U, or `xcodebuild test -project KeepFresh.xcodeproj -scheme KeepFresh -destination 'platform=iOS Simulator,name=iPhone 15'` (use any installed simulator name).
- Run a build after every change; earlier sessions edited `project.pbxproj` by hand without a compiler. Prefer adding files through Xcode so it maintains the project file.

## Secrets & safety
- `GoogleService-Info.plist` (repo root, used only by `feat/accounts`) holds a live Firebase API key and is **gitignored**; the GitHub repo (`MariaSultana20/KeepFresh`) is **public**. Never stage, print, or paste it. Run `git status` after any Xcode file operation (Xcode's drag-and-drop has staged it before).
- Don't add other secrets/keys to tracked files.

## Git
- Branch `main`. Local git identity is `MariaSultana20 <mariarifa2018@gmail.com>`; don't change git config.
- Stale `.git/*.lock*` leftovers exist from earlier sandboxed sessions; if git reports a lock error, confirm no git process is running before removing the lock.
