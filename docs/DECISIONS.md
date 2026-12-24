# KeepFresh — Locked Decisions

These override the original blueprint (which assumed Google+Facebook auth and Firestore).

1. **UI**: UIKit, programmatic, MVVM-C. No storyboards/XIBs. SwiftUI only for the stats on Home and the Insights screen (Swift Charts), hosted in UIKit, so all chart code lives in one framework.
2. **Auth**: none in 1.0 (decided 2026-12-18). Everyone uses the app as a guest from the first launch; App Review 5.1.1(v) rejects required sign-in when the features don't need an account, and with local-only data signing in gave nothing. Sign in with Apple + Google + email/password via Firebase Auth (Facebook dropped, guideline 4.8) is kept on branch `feat/accounts` and comes back in 1.1 together with sync, when an account has a purpose.
3. **Tabs**: Home, Items, Add Item, Shopping, Settings (Shopping replaced Notifications in Dec 2026; the scheduled-reminders list is now Settings › Reminders › Upcoming Reminders). Settings holds reminder and item defaults, appearance, data (History, Export, Import), the destructive rows (Delete All Items, Erase All Data) and About. Preferences live in a `SettingsStore` (UserDefaults) and are reset by Erase All Data.
4. **Backend v1**: local-only SwiftData, no server and no third-party SDKs (the app makes no network connections; product photos are bundled, from Pixabay only). No Firestore/Storage until a real multi-device need exists. Repository protocol keeps that swap isolated.
5. **Item model** includes `quantity`, `unit` (closed picker set, not free text), `purchaseDate`.
6. **Filter & Sort**: nav-bar `UIMenu` on Items (category filter + sort), not a dedicated screen — still open to revisit.
7. **Reminders**: default 7 days before expiry at 09:00 local (both changeable in Settings; changing the time reschedules every reminder); options 0/1/3/7/14/30 days; never schedule a past alert; deterministic identifiers.
8. **Status rules**: see `ExpiryStatusCalculator` (expired <today; expiring soon today…+N; good >N). N comes from an `ExpiryPolicy`: 7 by default, 3/5/7/14 in Settings. Date-only values.
9. **Palette intent**: primary green `#16A34A`, expired red `#FF3B30`, expiring orange `#FF9500` (implemented through `AppTheme`).
10. **Used / Thrown Away**: in v1. Items leave stock as Used or Thrown Away (Details buttons, Items swipes, Home context menu, batch Mark Used); each writes an `ItemEvent` to a local history that outlives the item and feeds the stats. Details asks how much for multi-quantity items; swipes and menus act on the whole item. Every action has a 5 s Undo toast (10 s with VoiceOver). Delete stays for mistakes and records nothing; Delete All Items keeps history; Erase All Data wipes it. Settings › Data › History lists and edits the records.
11. **Scan Label** (1.0, decided 2026-12-24): Add Item can fill name, category, size and expiry date from a package label, entirely on device: VisionKit's live text scanner where the phone supports it, otherwise a photo (taken or chosen) read with Vision. Fixed rules (`RuleBasedLabelReader`, `ExpiryDateParser`, `PackageSizeParser`) always run and give a complete result on every iPhone. The on-device FoundationModels language model, where available (iOS 26), only suggests the name and category; dates and sizes **never** come from it. A scan never overwrites what the user typed, a past date is never filled, an ambiguous day/month date offers both, and Undo restores the form. The scanned photo is never stored. No barcodes, no network.

## Still open (ask the user before building)
- iPhone-only (current)
- Is Settings › Upcoming Reminders' "currently scheduled" view enough for v1, or build a persisted read/unread history log?
