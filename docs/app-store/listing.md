# App Store listing (KeepFresh 1.0)

Source of truth for what is typed into App Store Connect. Edit here first, check the counts, then paste.
Count a field with: `printf '%s' "<text>" | wc -m`

## App Information
| Field | Value | Limit |
|---|---|---|
| Name | KeepFresh | 30 (9) |
| Fallback names if taken | KeepFresh: Expiry Tracker · KeepFresh – Food Expiry | 30 (25 · 23) |
| Subtitle | Expiry tracker & reminders | 30 (26) |
| Bundle ID | com.maria.keepfresh | |
| SKU | keepfresh-ios | |
| Apple ID (numeric) | _fill in after T22_ | |
| Primary language | English (U.S.) | |
| Category | Food & Drink (primary), Productivity (secondary) | |
| Content rights | Contains third-party content: Yes (bundled Pixabay photos; licence allows commercial use) | |
| Copyright | 2026 _your legal name_ | |

## URLs
| Field | Value |
|---|---|
| Support URL | https://mariasultana20.github.io/KeepFresh/support/ |
| Privacy Policy URL | https://mariasultana20.github.io/KeepFresh/privacy/ |
| Marketing URL | _(empty)_ |

Both pages are in this repo (`docs/support/`, `docs/privacy/`) and go live with the `gh-pages` push (T7).

## Promotional text (170; can change any time without review)
Count: 168

```
Know what's in your kitchen and when it expires. KeepFresh reminds you before food goes off, so less ends up in the bin. No account, no ads, nothing leaves your device.
```

## Keywords (100; comma-separated, no spaces after commas)
Count: 95

```
expiration,food waste,pantry,fridge,grocery,best before,use by,reminder,inventory,shopping list
```

Rules: don't repeat words already in the name or subtitle (keepfresh, expiry, tracker); no other apps' names, no "free", no prices (2.3.7).

## Description (4000)

```
KeepFresh keeps track of the food and household things you buy, and reminds you before they expire. Less goes in the bin, and you always know what's in the fridge.

TRACK WHAT YOU BUY
Add an item with its name, category, amount, and purchase and expiry dates. Pick one of the built-in product photos, take a picture, or choose one from your library, so you can spot it at a glance.

SCAN THE LABEL
Point the camera at a pack, or choose a photo of one, and KeepFresh fills in the name, size and expiry date for you to check. It never overwrites what you've typed, and the label is read on your iPhone.

REMINDERS BEFORE IT'S TOO LATE
Choose how many days before expiry you want a reminder, and at what time of day. When a reminder arrives, tap Used It or Remind Tomorrow right from the notification.

OPENED ITEMS
Mark something as opened and say how many days it keeps once open. KeepFresh then reminds you by that use-by date instead of the one on the label.

SEE WHAT'S NEXT
Home shows what expires this week, day by day. A calendar shows every expiry date ahead. The Items list has filters and sorting, and groups several packs of the same product together.

USED OR THROWN AWAY
Mark items as used or thrown away when they're gone. History keeps a record, and Insights shows how much you use compared with how much you throw away.

SHOPPING LIST
Keep a shopping list in the app. Add something you're running out of from its details page, and when you've bought what you ticked, add it straight back into stock.

YOUR DATA STAYS ON YOUR DEVICE
No account, no ads, no analytics. Everything you enter stays on your device. Export a backup file whenever you like, and Erase All Data removes everything.

Works in Light and Dark Mode, with Dynamic Type and VoiceOver.
```

Before pasting, check every paragraph against the build being submitted. **Never mention:** barcode scanning, sync, iCloud, widgets, Siri, Android, "coming soon", "AI", "Apple Intelligence", "#1", prices.
Scan Label reads printed text, not barcodes, and works on every iPhone; the on-device language model only improves the name where the phone has one, so the listing never promises it.
The last line stays: T19 passed Dark Mode and every text size up to AX5, and audited VoiceOver labels. Spoken VoiceOver is checked on a real iPhone in T20; drop "and VoiceOver" if that fails.

## What's New
Not shown for a first version. Leave empty.
