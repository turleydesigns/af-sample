# Launch checklist: AF Sample (iOS)

Bundle id `com.turleydesigns.afsample`, SKU `af-sample-ios`, team NVQMN45T46 (Turley Designs LLC). Cora never submits; Matt presses Submit.
Status any time: `python3 tools/asc.py status com.turleydesigns.afsample`.

## Done by the factory (no clicks)
- App skeleton, paywall (StoreKit 2), settings, onboarding, analytics to the hub, feature flags, privacy manifest.
- Icon and launch screen: `python3 tools/gen-icon.py .` (or `--source art.png`).
- Listing text, keywords, privacy answers, age rating answers, review notes: `python3 tools/aso.py .` writes `appstore/`.
- Live URLs (hub): site https://devbox.tail1b7793.ts.net:10000/af/af-sample/, privacy https://devbox.tail1b7793.ts.net:10000/af/af-sample/privacy, terms https://devbox.tail1b7793.ts.net:10000/af/af-sample/terms, support https://devbox.tail1b7793.ts.net:10000/af/af-sample/support.
- Tests + screenshots: `tools/ship-ios.sh test`, `tools/ship-ios.sh shots` (Mac, or GitHub with `--yes-gha`).
- Signed archive proof: `tools/ship-ios.sh archive`.

## Matt's clicks (about 5 minutes per app, in this order)
1. **Create the app record** (the API cannot). appstoreconnect.apple.com > Apps > **+** > **New App**:
   - Platforms: iOS. Name: `AF Sample`. Primary language: English (U.S.).
   - Bundle ID: `com.turleydesigns.afsample` (in the list once Cora ran `tools/asc.py ensure-bundle-id . --apply`, or after the first archive).
   - SKU: `af-sample-ios`. User access: Full Access. **Create**.
   - Reply "record af-sample".
2. **Agreements, once for the whole account** (skip if already done for another app): Business > Paid Apps agreement
   active, bank account, tax forms, EU trader status. Without it in-app purchases cannot be bought, even in sandbox.
3. **App Privacy** (the API cannot set it): the app > App Privacy > Get Started. Tick exactly what
   `appstore/privacy-labels.json` lists (Cora pastes it as a checklist). **Publish**.
4. **Look at the TestFlight build** on your iPhone (TestFlight app > AF Sample > Install). Reply "ok" or what to fix.
5. **Submit**: version 0.1.0 > **Add for Review** > **Submit to App Review**. Matt only.

## Cora after click 1 (API, same hour)
- `python3 tools/asc.py push-metadata . --apply`: name, subtitle, description, keywords, promo text, URLs,
  categories (PRODUCTIVITY), copyright, age rating, review contact and notes.
- `python3 tools/asc.py create-products . --apply`: subscription group "Pro" and products:
  - `com.turleydesigns.afsample.pro.yearly`: Pro yearly (auto, P1Y), $29.99
  - `com.turleydesigns.afsample.pro.monthly`: Pro monthly (auto, P1M), $4.99
  - `com.turleydesigns.afsample.pro.lifetime`: Pro lifetime (nonconsumable), $59.99
- `tools/ship-ios.sh all`: tests, screenshots, archive, TestFlight upload; then
  `python3 tools/asc.py upload-screenshots . --apply` (6.9-inch set from `appstore/screenshots/iphone-6.9`).
- Adds the internal TestFlight group so the build reaches Matt's phone, and checks every field shows ready.

## Risks App Review checks
- Paywall shows price, period, Restore, Terms of Use (EULA) and Privacy links (template does).
- Guideline 4.2 / 4.3: the app must do something real beyond the template list. Replace Features/Core first.
- Age rating form: answer the AI question Yes if the app has any AI feature.
- Support URL must load and show a way to contact us (hub support page does).
