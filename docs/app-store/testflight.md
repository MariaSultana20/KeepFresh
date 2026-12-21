# TestFlight test information (T29, T30)

App Store Connect ▸ TestFlight. Internal testing (T29) needs none of this; external testing (T30) needs the **Test Information** fields before its first Beta App Review, and **What to Test** for each build.
Count a field with: `printf '%s' "<text>" | wc -m`

## Test Information (once per app)
| Field | Value |
|---|---|
| Beta App Description | see below (4000) |
| Feedback Email | _the support address from T7_ |
| Marketing URL | _(empty)_ |
| Privacy Policy URL | https://mariasultana20.github.io/KeepFresh/privacy/ |
| Sign-in required | No |
| Contact (for Beta App Review) | same as `review-notes.md` |
| Review notes | paste the notes from `review-notes.md` |

### Beta App Description
```
KeepFresh keeps track of the food and household things you buy and reminds you before they expire. There's no account: everything stays on your iPhone.

Thanks for testing! Please use it as you normally would for a few days: add what's in your fridge and cupboards, let a reminder or two arrive, and mark things as used.
```

## What to Test (per build; 4000)

### 1.0 (1)
```
First build. Please try:
- Add a few items you really have, with expiry dates. Try a built-in photo, Take Photo and Choose from Library.
- Set one item to expire tomorrow and wait for the reminder. Long-press it and try Used It or Remind Tomorrow.
- Mark something as opened and check its new use-by date.
- Add things to the Shopping list, tick them off, and add them as items.
- Settings > Export Data > Full Backup, then open the file on your phone.

Tell us anything that's confusing, cut off or slow, and send a screenshot from TestFlight (take a screenshot in the app and tap Share Beta Feedback).
```

### Later builds
Start with what changed, then the one or two things to re-check. Keep it short; testers read it in the TestFlight app.

## Notes
- External groups: build → **Submit for Review** (Beta App Review, ~1 day). Builds after the first in the same version are often approved automatically.
- A public link can be limited to a number of testers; ~10 is enough for 1.0.
- Feedback (screenshots + comments) appears under TestFlight ▸ Feedback; crashes under TestFlight ▸ Crashes and in Xcode ▸ Organizer.
