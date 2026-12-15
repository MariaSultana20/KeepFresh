# KeepFresh — Locked Decisions

These override the original blueprint (which assumed Google+Facebook auth and Firestore).

1. **UI**: UIKit, programmatic, MVVM-C. No SwiftUI/storyboards/XIBs.
2. **Auth**: Sign in with Apple + Google + email/password via Firebase Auth. Facebook dropped (App Store guideline 4.8 requires an Apple option alongside other social logins; avoids Facebook review).
3. **Tabs**: Home, Items, Add Item, Notifications, Profile (not the mockup's History/More).
4. **Backend v1**: local-only SwiftData; Firebase for Auth only. No Firestore/Storage until a real multi-device need exists. Repository protocol keeps that swap isolated.
5. **Item model** includes `quantity`, `unit` (closed picker set, not free text), `purchaseDate`.
6. **Filter & Sort**: nav-bar `UIMenu` on Items (category filter + sort), not a dedicated screen — still open to revisit.
7. **Reminders**: default 7 days before expiry at 09:00 local; options 0/1/3/7/14/30 days; never schedule a past alert; deterministic identifiers.
8. **Status rules**: see `ExpiryStatusCalculator` (expired <today; expiring soon today…+7; good >7). Date-only values.
9. **Palette intent**: primary green `#16A34A`, expired red `#FF3B30`, expiring orange `#FF9500` (implemented through `AppTheme`).

## Still open (ask the user before building)
- iPhone-only (current)
- Fixed 7-day "expiring soon" threshold vs user-configurable.
- Is the Notifications tab's "currently scheduled" view enough for v1, or build a persisted read/unread history log?
- Mockup's "Mark as Used" action (distinct from Delete) in scope for v1?
