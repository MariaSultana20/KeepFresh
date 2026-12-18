# App Privacy answers (T25)

App Store Connect ▸ App Privacy. Must match `KeepFresh/PrivacyInfo.xcprivacy` and the policy (`docs/privacy/index.html`).

| Question | Answer |
|---|---|
| Privacy Policy URL | https://mariasultana20.github.io/KeepFresh/privacy/ |
| Do you or your third-party partners collect data from this app? | **No, we do not collect data from this app** |
| Resulting label | **Data Not Collected** |
| Tracking | No |

## Why "not collected"
Apple counts data as collected when it is sent off the device so that the developer or a partner can access it for longer than it takes to handle a request in real time.
- 1.0 has no account, no server, no analytics, no third-party SDKs and makes no network connections (DECISIONS #4).
- Items, photos, history, the shopping list and settings are stored with SwiftData / UserDefaults on the device only.
- **Backups** are files the user exports and sends wherever they choose; the developer never receives them.
- **Contact Support** opens the user's own mail app; anything sent is the user's choice, outside the app.
- **Privacy Policy** opens a static page on GitHub Pages in Apple's Safari view. GitHub may log the visit as any website does; the app sends nothing.

## Matching files
- `PrivacyInfo.xcprivacy`: `NSPrivacyTracking = false`, no tracking domains, `NSPrivacyCollectedDataTypes` empty, UserDefaults reason CA92.1.
- Policy: "What we collect: Nothing."
- After T28: Organizer ▸ Generate Privacy Report should list only KeepFresh, with no collected data.
