# KeepFresh — Status & Next Tasks (as of 2026-12-18)

> **1.0 has no sign-in** (DECISIONS #2). Branch `release/guest-only` removed the auth screens, Firebase/GoogleSignIn, the Account screen and Delete Account; Settings gained Erase All Data. Everything about auth below describes `feat/accounts`, which keeps that code for 1.1. App Store work is tracked in `docs/APP-STORE-ROADMAP.md`.

Current branch: `ui/full-refresh`, 13 commits ahead of `main` (`c97edba`), not yet merged. Latest: `b5c6627` center empty states · `53a1992` Item Details restyle · `f9bedf8` `Item.formattedQuantity` · `277262f` selection-mode VoiceOver · `1b18b0f` batch delete.

## Scan Label (`feat/label-scan`, 2026-12-24, branched from `feat/store-assets`)
- Add Item › **Scan Label** fills name, category, size and expiry date from a package label (DECISIONS #11). Live camera (`LabelScannerViewController`, VisionKit) where supported; otherwise Take Photo / Choose from Library, read with Vision (`LabelScanService`).
- Pure, tested readers: `ExpiryDateParser` (day/month order from the region, both offered when unclear; OCR slips), `PackageSizeParser`, `RuleBasedLabelReader`, `LabelScanMerger`, `LiveLabelReading`; fill rules in `LabelScanFiller` + `ItemEditorViewModel` (never overwrites typed fields, Undo).
- Verify on a real iPhone (T20): the live scanner and camera can't run in the Simulator. Still to add: OCR fixtures from real label photos (needs photos the owner is happy to commit to a public repo).

## PLAN-2026-12 features (`docs/PLAN-2026-12-features.md`, on `feat/demo-video`)
- On `main`: A+B settings & consumption, C, D same-name batches (#5/#6), E opened items (#8), F reminder planner + daily summary (#9).
- Branch `feat/shopping-list` (16 commits, not pushed, no PR):
  - **G Shopping list**: Shopping tab replaces Notifications (Upcoming Reminders moved to Settings; DECISIONS #3 updated). Add/check/swipe lines, share as text, "Add to List" toast after Used It, Item Details "Add to Shopping List", "Add Checked Items to KeepFresh" walks a prefilled Add Item form per line. Account deletion wipes the list.
  - **H Export & backup**: Settings › Data › Export Data → Full Backup (`.keepfreshbackup`, versioned JSON; asks about your photos only if there are some; catalog pictures never stored, re-fetched on import), Items CSV, History CSV. Import Backup → preview → Merge (newer edit wins) or Replace All (asks twice). Backups open from Files/Mail/AirDrop (cold launch and signed-out included). Delete Account offers "Export Data First".
- Not started: **I Household sharing** — waiting on Firebase setup (Firestore/Storage, CLI; changes DECISIONS #4).
- Verify on device: AirDrop/Mail open of a backup; large backups with many photos.

## Built
- Five-tab shell (`AppCoordinator`), `AppTheme` tokens, Dark Mode via dynamic colors, app icon (`scripts/generate-icon.sh` from SVG).
- (`feat/accounts` only) Real auth (`FirebaseAuthService`): Apple (nonce+SHA256), Google, email/password; session restored asynchronously via `restoreSession()` using an auth state listener (don't read `currentUser` synchronously at launch — it races Keychain restore). Sign Out confirms via action sheet and surfaces failures.
- `Item` (incl. optional `imageData`, `formattedQuantity`), `ExpiryStatus(Calculator)`, `CategoryIcon`; `ItemRepository` (SwiftData + in-memory).
- Item Editor (add/edit, shared ViewModel, tested): Custom reminder lead time; reminder presets constrained to the purchase–expiry window.
- Product photos: `ProductImageServiceProtocol` (bundled catalog photos, all from Pixabay via `scripts/fetch-item-images.py`; never blocks save) attaches a photo on save; rows and details show it with a category-symbol fallback.
- Local notifications (schedule/replace/cancel on save/delete); Notifications tab lists currently scheduled reminders.
- (`feat/accounts` only) Profile: inset-grouped list with an initials header, Name/Email rows, Sign Out, and Delete Account (deletes the Firebase account first, then local items/photos/reminders; `requiresRecentLogin` → "sign in again" alert). Edit Profile is a Cancel/Save sheet; the name change propagates to the Home greeting.
- Fetch failures in Home/Items/Notifications surface as alerts (no silent `try?`).
- Dynamic Type via `UIFontMetrics` + accessibility identifiers on Sign In/Profile/item rows.
- `-screenshotMode` launch flag + `scripts/capture-screenshots.sh` for seeded light/dark screenshots (README media).
- Privacy manifest (`KeepFresh/PrivacyInfo.xcprivacy`, in the app target; no collected data, UserDefaults CA92.1) and `ITSAppUsesNonExemptEncryption = NO`.

### UI refresh (`ui/full-refresh`, 2026-12-10)
- **Design tokens** (`AppTheme`): soft status tints (`softTint`, `*Soft`, stronger in Dark Mode), `Spacing` scale (xs…xxl), corner radii + hairline, `applyCardStyle(to:)`, scaled `largeTitle`/`statLabel` fonts.
- **Shared components**: `ItemRowView` — soft-tinted status badge that grows with Dynamic Type, 40pt icon chip, card style. `EmptyStateView` — tinted icon circle, optional message, real capsule CTA; hugs its content, callers center it. `PrimaryButton` gains `.secondary` style; buttons dim while pressed.
- **Home**: scrollable (no clipping at large text), first-load spinner, scaled summary cards read as one VoiceOver element, "See all" jumps to Items.
- **Items list**: rebuilt on `UICollectionView` list + diffable data source (animated changes, reconfigure on edit). Status segments pinned above the list; first-load spinner; empty/no-results views centered as the collection background; filter icon fills when a filter is active.
  - Swipe-to-delete: repository delete first, then cancel reminders only on success; haptic feedback.
  - Multi-select: long-press enters selection mode (system checkmarks, Cancel / Select All, "N Selected"); bottom-toolbar Delete with "Delete N Items" confirmation, reusing the single-delete path per item. VoiceOver hint/`.selected` trait adapt in selection mode.
- **Item Details**: icon chip or edge-to-edge photo in a card well, soft status badge, stacked actions (primary Edit over secondary tinted-red Delete).
- Also: `.gitignore` rule for `scripts/.pixabay-key` restored on this branch.

## Verify first in Xcode
1. Clean build + Cmd+U passes. Known: two `notificationIdentifiers` assertions in `ItemEditorViewModelTests` were already failing before `6030311`.
2. UI refresh pass on device/simulator: Items swipe-delete and multi-select delete (reminders cancelled only for deleted items), Home at largest accessibility text size, Light + Dark Mode on every restyled screen.
3. Fresh install opens straight onto Home; Settings › Erase All Data leaves every tab empty with no pending reminders.
4. `git status` clean of `GoogleService-Info.plist` and `scripts/.pixabay-key`.

## Backlog (suggested order; one commit each)
1. Merge `ui/full-refresh` into `main` once verified; refresh README screenshots (`scripts/capture-screenshots.sh`) for the new look.
2. Create the `KeepFreshUITests` target (not in `project.pbxproj` yet).
3. (1.1, `feat/accounts`) Account deletion: verify with a throwaway Firebase account, and add Sign in with Apple token revocation.
4. Remaining UI refresh screens: Item Editor, Notifications.
5. Category-string normalization (trim, case-fold) in editor/repository + tests.
6. Persisted notification history (read/unread, mark all read, clear) — only if confirmed for v1 (see `docs/DECISIONS.md` → Still open).
7. Share the `KeepFresh` scheme; App Store metadata, TestFlight prep.
8. (Optional) Firestore/Storage sync behind `ItemRepository`.

## Known tech notes
- `SceneDelegate` is the composition root and also hosts the screenshot-mode router; `scene(_:openURLContexts:)` handles only backup files.
- The project has no SPM packages. On `feat/accounts`, Firebase and GoogleSignIn are SPM dependencies and `Info.plist` has the Google `REVERSED_CLIENT_ID` URL scheme.
- Branch `feat/bundled-item-images` exists alongside `main` (image-fetch script work using a Pixabay key).
- Longer history lives in the claude.ai "KeepFresh" project docs (not available in Xcode); everything needed to continue is in this repo.
