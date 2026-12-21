# Age rating, category, price, countries, EU trader status (T26)

## Age rating
Apple's questionnaire (ratings 4+, 9+, 13+, 16+, 18+). Answer **None / No** to every content question.

| Area | Answer | Note |
|---|---|---|
| Violence, sexual content, profanity, horror, drugs, alcohol, tobacco | None | |
| Medical or treatment information | None | Items can be medicines, but the app only tracks dates; it gives no medical advice. |
| Gambling, simulated gambling, contests, loot boxes | No | |
| Unrestricted web access | No | The only web view is the privacy policy at a fixed URL. |
| User-generated content, messaging, chat | No | Notes and photos stay on the device and are never shared with other users. |
| Parental controls, age assurance | No | |
| **Expected rating** | **4+** | |

## Category
- Primary: **Food & Drink**
- Secondary: **Productivity**

## Price and availability
- Price: **Free**. No in-app purchases.
- Countries: all **except China mainland** (needs an ICP filing number; not checked whether that applies to an app with no network use). _Decide before T31._
- Pre-order: off.

## EU Digital Services Act trader status
- Set once for the account: App Store Connect ▸ Business. Without it the app is not offered in the EU.
- **Non-trader:** a private person publishing with no business purpose (free, no ads, no income).
- **Trader:** if this is part of a business. Then your address, phone and email are shown on the EU store page.
- _Your decision:_ ______

## Other fields
- Content rights: contains third-party content **Yes**; we have the rights (Pixabay licence; credited in Settings › About).
- Encryption: answered by `ITSAppUsesNonExemptEncryption = NO` in Info.plist.
- Accessibility Nutrition Labels (optional; claim only what was tested on every common task):
  - **Dark Interface:** Yes (T19, every screen).
  - **Larger Text:** Yes (T19, every screen up to AX5).
  - **VoiceOver:** Yes only after T20 confirms it spoken on a real iPhone; T19 audited the labels.
  - Voice Control, Sufficient Contrast, Differentiate Without Color Alone, Reduced Motion, Captions, Audio Descriptions: not tested, leave unclaimed.
