#!/usr/bin/env python3
"""Write LAUNCH.md for one stamped app: what Cora does through the API and the exact clicks only Matt can make.

Usage: launch-checklist.py [app_dir]     (reads app.json for iOS apps, app.config.json for web apps)
Never use an em dash (U+2014) in this file.
"""
import json
import sys
from pathlib import Path


def ios(cfg: dict) -> str:
    b, name, slug = cfg["bundleId"], cfg["name"], cfg["slug"]
    sku = f"{slug}-ios"
    prods = "\n".join(f"  - `{p['id']}`: {p['name']} ({p['type']}{', ' + p['period'] if p.get('period') else ''}), ${p['price']}"
                      for p in cfg["store"]["products"])
    return f"""# Launch checklist: {name} (iOS)

Bundle id `{b}`, SKU `{sku}`, team NVQMN45T46 (Turley Designs LLC). Cora never submits; Matt presses Submit.
Status any time: `python3 tools/asc.py status {b}`.

## Done by the factory (no clicks)
- App skeleton, paywall (StoreKit 2), settings, onboarding, analytics to the hub, feature flags, privacy manifest.
- Icon and launch screen: `python3 tools/gen-icon.py .` (or `--source art.png`).
- Listing text, keywords, privacy answers, age rating answers, review notes: `python3 tools/aso.py .` writes `appstore/`.
- Live URLs (hub): site {cfg['urls']['site']}, privacy {cfg['urls']['privacy']}, terms {cfg['urls']['terms']}, support {cfg['urls']['support']}.
- Tests + screenshots: `tools/ship-ios.sh test`, `tools/ship-ios.sh shots` (Mac, or GitHub with `--yes-gha`).
- Signed archive proof: `tools/ship-ios.sh archive`.

## Matt's clicks (about 5 minutes per app, in this order)
1. **Create the app record** (the API cannot). appstoreconnect.apple.com > Apps > **+** > **New App**:
   - Platforms: iOS. Name: `{cfg['aso']['title']}`. Primary language: English (U.S.).
   - Bundle ID: `{b}` (in the list once Cora ran `tools/asc.py ensure-bundle-id . --apply`, or after the first archive).
   - SKU: `{sku}`. User access: Full Access. **Create**.
   - Reply "record {slug}".
2. **Agreements, once for the whole account** (skip if already done for another app): Business > Paid Apps agreement
   active, bank account, tax forms, EU trader status. Without it in-app purchases cannot be bought, even in sandbox.
3. **App Privacy** (the API cannot set it): the app > App Privacy > Get Started. Tick exactly what
   `appstore/privacy-labels.json` lists (Cora pastes it as a checklist). **Publish**.
4. **Look at the TestFlight build** on your iPhone (TestFlight app > {name} > Install). Reply "ok" or what to fix.
5. **Submit**: version {cfg['version']} > **Add for Review** > **Submit to App Review**. Matt only.

## Cora after click 1 (API, same hour)
- `python3 tools/asc.py push-metadata . --apply`: name, subtitle, description, keywords, promo text, URLs,
  categories ({cfg['aso']['primaryCategory']}), copyright, age rating, review contact and notes.
- `python3 tools/asc.py create-products . --apply`: subscription group "{cfg['store']['groupName']}" and products:
{prods}
- `tools/ship-ios.sh all`: tests, screenshots, archive, TestFlight upload; then
  `python3 tools/asc.py upload-screenshots . --apply` (6.9-inch set from `appstore/screenshots/iphone-6.9`).
- Adds the internal TestFlight group so the build reaches Matt's phone, and checks every field shows ready.

## Risks App Review checks
- Paywall shows price, period, Restore, Terms of Use (EULA) and Privacy links (template does).
- Guideline 4.2 / 4.3: the app must do something real beyond the template list. Replace Features/Core first.
- Age rating form: answer the AI question Yes if the app has any AI feature.
- Support URL must load and show a way to contact us (hub support page does).
"""


def web(cfg: dict) -> str:
    name, slug = cfg.get("name", "App"), cfg.get("slug", "app")
    return f"""# Launch checklist: {name} (web SaaS)

Hosted on the devbox behind the Tailscale Funnel path `/{slug}` (free). Stripe is test mode only until Matt
switches it.

## Done by the factory (no clicks)
- Landing (ASO/SEO copy from app.config.json), waitlist or open signup, auth, the app area, settings, data export,
  account deletion, privacy, terms, support, first-party analytics, health check.
- Deploy: `bin/factory web-deploy <dir>` (build, keepalive registry, funnel path). Liveness: `/{slug}/api/health`.

## Matt's clicks
1. **Stripe test key, once for all web apps** (Continuum account): dashboard.stripe.com > Developers > API keys >
   toggle **Test mode** > reveal the secret key > paste it into `/mnt/volume-nbg1-1/clawd-offload/app-factory-host/stripe-test.env`
   as `STRIPE_SECRET_KEY=sk_test_...` (Cora never asks for it in chat).
2. **A real domain (optional, for launch)**: buy or pick a subdomain and point it at Vercel or the box; until then the
   funnel URL works. Name the domain and Cora wires it.
3. **Go live with payments**: only when Matt says so; it is a deliberate code change (the template refuses live keys).

## Cora
- Sets `STRIPE_MODE=test`, creates the test products and prices, runs one test checkout with Stripe's 4242 card,
  confirms the webhook marks the plan, and reports.
- Watches signups, waitlist and events in the app's SQLite (`data/app.db`).
"""


def main() -> None:
    app = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    if (app / "app.json").exists():
        out = ios(json.loads((app / "app.json").read_text()))
    else:
        out = web(json.loads((app / "app.config.json").read_text()))
    assert chr(0x2014) not in out
    (app / "LAUNCH.md").write_text(out)
    print(f"wrote {app / 'LAUNCH.md'}")


if __name__ == "__main__":
    main()
