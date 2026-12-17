# KeepFresh — Progress Log

Working log for agent sessions. **Read this before every task; append an entry after every task.**
Newest entries at the bottom. Long-lived context lives in `CLAUDE.md`, `docs/STATUS.md`, `docs/DECISIONS.md` — this file tracks day-to-day progress between those.

## Current state (snapshot 2026-12-17)
- Phase E (opened items) on `feat/opened-items` (7 commits off `main` @ 919ab8f). Phase F (reminder planner + daily summary) on `feat/reminder-planner`, **stacked on** `feat/opened-items` (8 commits). Neither pushed nor merged. 358 unit tests pass on `feat/reminder-planner`.
- Reminders: one `ReminderPlanner` builds the full schedule (≤60 regular + 4 snoozes); `ReminderSyncService` syncs it after every item/settings change. Items no longer store notification ids (`ItemEntity` keeps an always-empty column).
- Earlier snapshot items (user photo, Add Item form, Profile redesign on `feat/profile-redesign`) unchanged; see log below.
- Open backlog: see `docs/STATUS.md` → Backlog.

## Log

### 2026-12-11 — Center all empty states + even internal spacing
- `EmptyStateView`: bumped base inter-element stack spacing `sm`→`md` (even gaps: icon→title 16, title→message 12, message→button 16); added shared `makeCenteredContainer()` (full-size container centring the view against the safe area), replacing Items' private `static centering(_:)`.
- `ItemsViewController`: now uses `makeCenteredContainer()` for both empty backgrounds; deleted the private helper. No visual change.
- `NotificationsViewController`: moved the empty state out of the scroll content stack into a full-viewport `emptyContainer` pinned to the safe area; `refresh()` toggles `emptyContainer`/`scrollView` via `isHidden`. Empty state now sits centered mid-screen instead of at the top.
- `HomeViewController`: wrapped the "Nothing expiring soon" empty state in a container that centres within its own bounds; a `.defaultHigh` bottom constraint pins it to `scrollView.frameLayoutGuide.bottom` while shown, so it fills and centres in the space below the summary cards. Constraint deactivated when rows are shown.
- Follow-up (same day): per screenshot feedback, the empty-state card now fills the width with side-margin padding instead of hugging its content. `makeCenteredContainer()` pins the card leading/trailing with `screenMargin` (dropped the centerX + leading≥/trailing≤ hug); Home's container pins leading/trailing to its (already-margined) edges. Vertical centering unchanged.
- Builds clean. Not committed. Next: optional simulator spot-check of each empty state (no-data) + Dynamic Type/Dark Mode.

### 2026-12-11 — Move selection-mode Delete into the nav bar
- `ItemsViewController`: in multi-select mode the batch Delete lived in a bottom toolbar (`setToolbarHidden`), which rendered behind the Items tab bar and was unreachable. Moved Cancel + Delete to `navigationItem.rightBarButtonItems` (Cancel trailing, Delete just inside); dropped the toolbar show/hide. Select All stays on the left. Updated the stale `deleteBarButton` comment. Builds clean; no new issues.
- Not committed.

### 2026-12-11 — Create progress log
- Created `progress.md` (this file) and seeded it with current branch state.
- Not committed (untracked, like `CLAUDE.md`/`docs/`).
- Next: whatever the user asks; read this file first.

### 2026-12-11 — Update docs/STATUS.md
- Rewrote `docs/STATUS.md` (was dated 2026-11-13): added a "UI refresh" section for the 13 `ui/full-refresh` commits, and folded in work since 2026-11-13 (product photos, reminder window, privacy manifest, fetch errors, Dynamic Type, screenshot mode, app icon).
- Reworked backlog: removed shipped items; added merge-branch, Xcode wiring (`PrivacyInfo.xcprivacy` + `KeepFreshUITests` target not in `project.pbxproj`), account deletion (UI test already expects `delete-account-button`, feature not built), remaining screens to restyle.
- Not committed.

### 2026-12-11 — Token-usage investigation
- `CLAUDE.md` ≈ 5.7 KB (~1.5k tokens); no `AGENTS.md`, no global CLAUDE.md, no hooks; memory < 1 KB. Not the cause.
- Session start costs ~65k tokens before any work (tool schemas, MCP server instructions, skill listing).
- Main cause: long sessions. Past transcripts: one session had 238 calls averaging ~169k context each (~40M input tokens total); another 119 calls at ~155k (~18M).
- `~/.claude/settings.json` sets `autoCompactWindow: 1000000` for every model, so context isn't compacted until ~1M tokens.
- Suggested (not applied): lower `autoCompactWindow` (e.g. 200k), start a fresh session per task (progress.md carries context), disable unused MCP connectors.

### 2026-12-11 — Put the progress-log rule in CLAUDE.md
- Added a "Progress log (required, every task)" section to `CLAUDE.md` and listed `progress.md` in its read-first order. Before this, the rule lived only in Claude's local memory.
- Not committed.

### 2026-12-11 — Token-saving config
- `~/.claude/settings.json` (global, all projects): `autoCompactWindow` 1,000,000 → 200,000 for every model. Backup of old file in this session's scratchpad.
- New `.claude/settings.local.json` (this project only, gitignored): deny rules for MCP servers Figma, Claude in Chrome, computer use, Claude Docs. Remove a line there to re-enable one.
- `.gitignore`: added `.claude/settings.local.json` (uncommitted change).
- Takes effect in new sessions.

### 2026-12-11 — Resolve PR #2 merge conflicts (ui/full-refresh ← main)
- Merged `origin/main` (PR #1 bundled item images) into `ui/full-refresh` in a temp worktree; commit `20124c2`, pushed to `origin/ui/full-refresh`.
- Conflicts: `.gitignore` (kept both Pixabay ignore lines); `ItemRowView` + `ItemDetailsViewController`: main removed `CategoryIcon.symbolName`, so the no-photo fallback uses main's colourful `CategoryIcon.image(for:)` (aspect-fit, clear bg, no tint chip); photos keep the refresh's themed corner radius; details keep main's adaptive 120/64pt `iconWidthConstraint`.
- All Swift compiled clean; full build/tests not run in the worktree (missing gitignored `GoogleService-Info.plist` + untracked docs). Note: the app target copies `CLAUDE.md`/`docs/*.md` as bundle resources — likely unintended.
- Local `main` is still behind `origin/main` (c97edba vs 06aeef9). Next: run Cmd+U on `ui/full-refresh` in Xcode, spot-check row/detail icons, then merge PR #2.

### 2026-12-11 — Stop bundling markdown docs into the app
- `project.pbxproj`: removed the 4 `PBXBuildFile` entries + Copy Bundle Resources entries for `CLAUDE.md`, `README.md`, `docs/STATUS.md`, `docs/DECISIONS.md`. File references kept so they still show in Xcode's navigator.
- Build succeeded on `main`; built `.app` contains no `.md`. Committed on local `main` as `4a2663b` (not pushed; local main is 1 ahead, 8 behind origin). `ui/full-refresh` (PR #2) has the same entries; this fixes it once main and the PR meet (identical lines on both sides, no conflict expected).

### 2026-12-11 — Pull + push main
- PR #2 (`ui/full-refresh`) had been merged on GitHub (`093530f`). Stashed staged docs, rebased local `main` onto `origin/main`; resolved a `project.pbxproj` conflict (kept upstream's CategoryIcon/ProductCatalog test entries, dropped the md resources). Commit is now `13fcef0`.
- Build succeeded, no `.md` in `.app`; `KeepFreshTests` passed. Pushed `main` (in sync with origin). Staged files restored. `scripts/.pixabay-key` now ignored by the merged `.gitignore`.

### 2026-12-11 — Add Item form: grouped layout, category picker, stepper, keyboard flow
- Commits on `main` (pushed to origin): `09bba33` grouped inset form + padding · `9e9f907` `-screenshotScreen newItem` route · `d2cd939` Name auto-focus in Add mode · `3622ed6` quantity −/+ stepper (VM `steppedQuantity`) · `6cc8c17` searchable `CategoryPickerViewController`/`ViewModel` (pushed by `AddItemCoordinator`; alias match e.g. "drinks"→Beverages; `+ Add "X"` when nothing matches; custom categories read back from saved items; "Other" dropped from presets) · `7d6a124` Return/Next: Name → picker (search focused) → Quantity → Next → Note → Done · `ca2b909` value-under-label rows + segment font refresh at accessibility text sizes.
- Verified: full `KeepFreshTests` pass. Checked in the Simulator (iPhone 17e, plus Pro Max layout): light, dark, and AX5 text, the Return chain, back-out refocuses Name, "dairy" shows no Add row, and saving an item.
- Not checked: no iPhone SE simulator installed (17e, 390pt, is the narrowest tested). Edit mode was only covered by the VM tests this round.
- Next: update `docs/STATUS.md` (backlog #5).

### 2026-12-11 — Plan: Items status segments (clipping + status colours)
- Planning only, no code changed. Cause: `ItemsViewController.statusFilterControl` is a stock `UISegmentedControl` with equal-width segments, so "Expiring Soon" gets 1/4 of the width.
- Proposed: content-proportional widths, a shared `UISegmentedControl` Dynamic Type helper (also replaces `applyReminderSegmentFonts`), a pop-up menu button in place of the segments when titles don't fit, and a selected-segment tint taken from `ExpiryStatus.softColor`/`color`. Rejected: horizontal scrolling and multi-line segments.
- Approved with the orange fix; done below.

### 2026-12-11 — Items status filter: no clipping + status colours
- Commits on local `main` (not pushed): `2670dc3` content-sized segments · `54ea96d` `UISegmentedControl.scalesTitleFont(...)` extension (`Shared/UISegmentedControl+DynamicType.swift`, also replaces the reminder picker's copy) · `f889d87` `Shared/AdaptiveSegmentedControl` (segments while they fit, else a "Status: …" pop-up menu; Items font cap 28pt) + 7 tests · `2de3a50` `AppTheme.Color.expiringSoonText` #A34700 light / #FF9500 dark via `ExpiryStatus.textColor` (row badge, details badge + expiry caption, Home count) · `bcefbbf` selected segment tinted with status soft fill + text colour; coloured dots in the menu.
- New files were added to `project.pbxproj` by hand (names with `+` must be quoted there).
- Verified: 85 `KeepFreshTests` pass; iPhone 17e Simulator, light + dark, Large / xxxL (segments) and AX1 / AX5 (menu, wraps at AX5), selecting from both segments and menu filters the list.
- Known: iOS drops menu images at accessibility sizes, so the dots only show when the menu appears at smaller sizes. Red #FF3B30 (2.6:1) and green #16A34A (2.5:1) badge text also fail WCAG AA in light mode — not changed. At AX5 the item rows truncate names to a few letters (pre-existing, separate).

### 2026-12-13 — Demo walkthrough video (Muslim persona)
- `SceneDelegate.swift`: new `-screenshotMode -screenshotScreen demo` route runs the full `AppCoordinator` (real navigation, Add tab works) on in-memory fakes, signed in as demo persona "Aisha" (`aisha.rahman@example.com`) via a private `DemoAuthService`. `DemoSupport` seeds 13 items: halal chicken/lamb, Medjool dates (iftar), samosas, paratha, basmati, masoor dal, dahi, naan, etc., across all statuses. Existing screenshot routes unchanged.
- Recorded `docs/media/keepfresh-demo.mp4` (~86 s, 886×1922, 4 MB) on iPhone 17 Pro sim: Home → item details → Items + filters → Add "Halal Beef Keema" → Notifications → Profile → Home (counts update).
- Build succeeded. Not committed (code + video).

### 2026-12-13 — Voiceover for the demo video
- Narrated `docs/media/keepfresh-demo.mp4` with the macOS `say` voice Samantha: 12 lines timed to the scenes, mixed with ffmpeg, loudness-normalised to -16 LUFS. Saved to `~/Desktop/KeepFresh-demo-voiceover.mp4` (85.6 s, 5.2 MB). Repo copy unchanged (silent). Nothing committed.

### 2026-12-13 — Female South Asian voiceover
- User asked for a ~25-year-old female Bangladeshi voice. Closest installed macOS voices: Tara (en_IN, female) and Piya (bn_IN, female Bengali). No en_BD voice exists; neither is premium/neural.
- `~/Desktop/KeepFresh-demo-voiceover.mp4` now uses Tara at rate 165 (replaced the Samantha version). Alternative `~/Desktop/KeepFresh-demo-voiceover-bangla-accent.mp4` uses Piya, with a few lines shifted to avoid overlaps. Couldn't listen to them, so the user should pick. Nothing committed.

### 2026-12-15 — Plan: user photo (camera + library) for items
- Planning only, no code changed. Proposed a tappable photo well at the top of the Item Editor (Add + Edit), plus the same menu from the Item Details photo. The menu offers Take Photo / Choose from Library / Remove Photo.
- Library uses `PHPickerViewController` (no permission). Camera uses `UIImagePickerController`, which needs `NSCameraUsageDescription`, asked when first tapped, with a Settings alert if denied. Photos are downscaled to JPEG before saving.
- Found: `ItemEditorViewModel.save` replaces `imageData` with the catalog match on every save and clears it on rename. A user photo would be overwritten, so this needs a stored "user photo" flag (new optional field on `Item`/`ItemEntity`).
- Waiting on user approval before building.

### 2026-12-15 — Plan: Home stats, review-driven features, duplicate names, Settings tab
- Planning only, no code changed. Proposed phases: (A) Settings tab replacing Profile (`SettingsStore` protocol + UserDefaults/in-memory impls; account header row → Account screen with Edit Profile / Sign Out / Delete Account); (B) "Use / Discard" item outcomes kept as history (new `consumedAt`/`outcome` fields), which several stats depend on; (C) Home stats: this-week timeline, next-to-expire, category breakdown, then used-vs-wasted once B exists; (D) duplicate names: one `Item` per batch, grouped in the list by normalized name, Add flow offers "add to existing" when name + expiry match; (E) backlog: barcode scan, storage location, opened-date shelf life, daily digest, widget, CSV export.
- Constraint noted: Swift Charts is SwiftUI-only, so charts would be hand-drawn UIKit views.
- Open: approve Mark as Used/Wasted (DECISIONS "Still open") and configurable expiring-soon window.
- 2026-12-15 decision: the automatic built-in photo stays exactly as it is. A user photo sits on top of it: the user's photo wins while set, and Remove Photo brings back the automatic one. The automatic lookup only changes in one way: it skips items that have a user photo.
- 2026-12-15 decision: Remove Photo (shown only when the item has a user photo) clears it, and the automatic built-in photo for the item's *current* name shows again, or the category icon if there's no match. In the editor the preview updates right away and Cancel undoes it. On Item Details it saves immediately after a short confirmation.

### 2026-12-15 — Built: user photo (camera + library) for items
- Five commits on `main` (not pushed): `3868000` `hasUserPhoto` flag on `Item`/`ItemEntity` (optional, lightweight migration) so saves keep a user photo · `93a2a8d` `ItemPhotoProcessor` (1024px JPEG, q 0.7) · `af93694` editor view model holds/replaces/removes the user photo; one `automaticPhotoData(forName:)` rule drives preview + save · `fe1aa88` `ItemPhotoWellView` at the top of the form + `Shared/ItemPhotoPicker` (PHPicker; camera with permission + Open Settings alert) + `NSCameraUsageDescription` · `2490d87` Item Details: tap the picture for the same menu, saves at once, Remove asks first; logic in tested `ItemPhotoUpdater`.
- Verified: full `KeepFreshTests` pass; Simulator (iPhone 17 Pro, iOS 26.4) library pick → preview → Remove restores the automatic photo in the editor and on Details; dark mode; large text. The iOS 26 Simulator offers Take Photo, but the real camera still needs a device test.
- Open: test camera capture + denied-permission alert on a real iPhone.

### 2026-12-15 — Fix: Item Details rows at large text
- `be7064f`: `DetailRow` moves the trailing detail ("Expires in 2 days") under the value at accessibility text sizes (switches live on trait change); titles wrap. Checked in Simulator at AX-XL and default size.
- Noticed (not fixed): Edit/Delete buttons on Details keep a fixed height, so their text fills the button at the largest sizes.

### 2026-12-15 — Profile (account) screen redesign + account deletion (branch `feat/profile-redesign`)
- `20c536b` refactor: Profile as an inset-grouped list + UIKit-free `ProfileViewModel` (initials, name/email fallbacks, version) + tests.
- `a1ec3f1` polish: Edit Profile as a Cancel/Save page sheet (scaled font, `.name` autofill, clear button, auto-focus, Return saves, Save only for a valid changed name, swipe-down asks to discard).
- `442d327` feat: `AuthServiceProtocol.deleteAccount()` (Firebase `User.delete()`, `AuthError.requiresRecentLogin`), `ItemRepository.deleteAll()`, `NotificationServiceProtocol.cancelAll()`, `AccountDeletionService` (provider first, then local wipe) + tests incl. in-memory SwiftData.
- `aba082f` feat: Delete Account row + confirmation, progress/blocked input, error alert, footer; `onAccountDeleted` → sign-in.
- `be7064f` (Item Details truncation fix) landed on this branch from another session.
- 121 unit tests pass. Simulator (iPhone 17e): light/dark, AX5, edit/save, discard guard, delete → sign-in (demo route).
- Uncommitted on purpose: `DemoAuthService.deleteAccount()` stub in `SceneDelegate.swift` (user's WIP file), `docs/STATUS.md` updates.
- Open: real Firebase delete incl. stale session; SIWA token revocation; UI tests need a signed-in session (iOS 26 shows the action sheet as a popover, so check `app.buttons["Cancel"]` still resolves).

### 2026-12-15 — Fix Name row staying highlighted after Edit Profile Cancel
- `ProfileViewController.didSelectRowAt`: deselect the Name row before presenting Edit Profile. A page sheet doesn't trigger Profile's `viewWillAppear` on dismiss, so the row stayed grey after Cancel.
- Built; checked in the Simulator (tap Name → Cancel → row not highlighted). Not committed yet.

### 2026-12-15 — Commit working tree
- `da35fd9` fix (Name row deselect) · `17720cf` chore (demo route in `SceneDelegate`) · `67b7613` docs (`CLAUDE.md`, `docs/DECISIONS.md`, `docs/STATUS.md`, `progress.md`, `.claude/settings.json`) on `feat/profile-redesign`. Not pushed.
- Left untracked: `docs/media/keepfresh-demo.mp4` (4 MB, public repo).

<<<<<<< Updated upstream
### 2026-12-16 — Phase D: same-name batches (`feat/same-name-batches`)
- `fee66fb` ItemGrouping · `bcbeda5` grouped Items list · `d0c8008` batch hint while typing a name · `f952faa` add-to-existing or keep-separate on save · `73e586a` Other Batches + Buy Again on Item Details · `9c34691` Use Oldest swipe + VoiceOver action on group rows · `c8b693b` second milk batch in demo data · `9c9874c` merged `main` in.
- All six Phase D sub-tasks done; unit tests pass on the merged branch. Branch pushed to `origin/feat/same-name-batches`; no PR yet.
=======
### 2026-12-17 — Phase E: opened items (branch `feat/opened-items`)
- From `docs/PLAN-2026-12-features.md` (file lives on `feat/demo-video`, not `main`). Commits: `665e698` opened date + shelf life on items · `4f96481` effective expiry date everywhere (earlier of printed vs opened+N days) · `4378227` suggested shelf life per category · `25178a5` Mark as Opened on Item Details · `f6258c6` split a multi-pack when one is opened · `9313212` Add form "Already opened?" · `88f41dd` opened state in rows/details.
- Choices: Undo Opened on a split unit just clears it; Add form doesn't remember chosen days; Pantry stands in for the missing Sauces category; edit mode hides Already Opened; no opened demo seed.
- 321 tests pass.

### 2026-12-17 — Phase F: reminder planner + daily summary (branch `feat/reminder-planner`, stacked on E)
- `09f6fd4` ReminderPlanner · `9a9bdff` sync from a full plan · `dfd4b9c` sync after every change (`ReminderSyncingItemRepository` decorator, debounced) · `008e040` stay under iOS's 64 limit (60 + 4 snoozes) · `bb3dc5c` Settings ▸ Reminder Style: Per Item / Daily Summary (expandable summary rows on Notifications) · `fc93aaf` tapping a reminder opens the item (summary → Items filtered to Expiring Soon; works from cold launch via pending route) · `78d7c12` Used It / Remind Tomorrow notification actions (background) · `2ec91be` stop storing notification ids on items; notification service only passed where used.
- Choices: sync gated on sign-in (no permission prompt over Sign In); editing an item clears its snooze; snoozes stay per item in summary mode; summary notifications have no actions; tapping a reminder dismisses any open sheet incl. an Add Item draft.
- 358 tests pass. Not verified on device: notifications actually firing, Lock Screen actions, cold-launch tap routing.
- Next: device check of the above; decide merge order (E then F) / PRs.
>>>>>>> Stashed changes
