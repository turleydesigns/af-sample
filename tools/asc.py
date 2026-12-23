#!/usr/bin/env python3
"""App Store Connect API for the app factory (the same API key that uploads Famjam and Greenhouse builds).

Key: ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH env vars, else the factory defaults below. Only key NAMES and
paths are ever printed, never the key. Every write is a dry run unless --apply is passed.

Usage:
  asc.py status <bundle_id>                 app record? bundle id registered? latest builds + processing state
  asc.py apps                               every app record (name, bundle id, sku)
  asc.py ensure-bundle-id <app_dir> [--apply]   register the explicit bundle id (Xcode would do it on first archive)
  asc.py push-metadata <app_dir> [--apply]  listing text, URLs, categories, age rating, review contact from appstore/
  asc.py create-products <app_dir> [--apply]    subscription group, subscriptions and one-time products from app.json
  asc.py upload-screenshots <app_dir> [--apply] appstore/screenshots/iphone-6.9 into the editable version
  asc.py builds <bundle_id>                 builds for the app, newest first

What the API cannot do (Matt clicks, see LAUNCH.md): create the app record, accept agreements / banking / tax,
App Privacy answers, sandbox testers, and Submit for Review. This script never submits anything.
Never use an em dash (U+2014) in this file.
"""
import hashlib
import json
import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

DEFAULT_KEY_ID = "9TJT2Q98FS"
DEFAULT_ISSUER = "69a6de76-0955-47e3-e053-5b8c7c11a4d1"
DEFAULT_KEY_DIR = "/home/coder/.secrets/appstore"
BASE = "https://api.appstoreconnect.apple.com"


def key_config() -> tuple:
    kid = os.environ.get("ASC_KEY_ID", DEFAULT_KEY_ID)
    iss = os.environ.get("ASC_ISSUER_ID", DEFAULT_ISSUER)
    path = os.environ.get("ASC_KEY_PATH") or str(Path(os.environ.get("ASC_KEY_DIR", DEFAULT_KEY_DIR)) / f"AuthKey_{kid}.p8")
    if not Path(path).exists():
        alt = Path.home() / "private_keys" / f"AuthKey_{kid}.p8"
        path = str(alt) if alt.exists() else path
    return kid, iss, path


def token() -> str:
    import jwt  # PyJWT + cryptography
    kid, iss, path = key_config()
    if not Path(path).exists():
        sys.exit(f"App Store Connect key not found (ASC_KEY_PATH / {path}). Set ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH.")
    now = int(time.time())
    return jwt.encode({"iss": iss, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
                      Path(path).read_text(), algorithm="ES256", headers={"kid": kid, "typ": "JWT"})


_TOKEN = None


def call(method: str, path: str, body: dict = None) -> dict:
    global _TOKEN
    _TOKEN = _TOKEN or token()
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Authorization": f"Bearer {_TOKEN}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")[:800]
        raise SystemExit(f"{method} {path} -> HTTP {e.code}: {detail}")


def get(path: str) -> dict:
    return call("GET", path)


def app_for(bundle: str):
    d = get(f"/v1/apps?filter[bundleId]={bundle}&fields[apps]=name,bundleId,sku")
    return (d.get("data") or [None])[0]


def load_app(app_dir: str) -> tuple:
    app = Path(app_dir).resolve()
    return app, json.loads((app / "app.json").read_text())


def plan(apply: bool, what: str, method: str, path: str, body: dict = None) -> dict:
    if not apply:
        print(f"DRY  {method} {path}  ({what})")
        return {}
    print(f"DO   {method} {path}  ({what})")
    return call(method, path, body)


# ---------------- read commands ----------------

def cmd_apps() -> None:
    for a in get("/v1/apps?fields[apps]=name,bundleId,sku&limit=200")["data"]:
        print(f"{a['id']}  {a['attributes']['bundleId']:45s} {a['attributes']['name']}  (sku {a['attributes']['sku']})")


def cmd_status(bundle: str) -> None:
    kid, iss, path = key_config()
    print(f"key: ASC_KEY_ID={kid} ASC_ISSUER_ID=set ASC_KEY_PATH={'present' if Path(path).exists() else 'MISSING'}")
    b = get(f"/v1/bundleIds?filter[identifier]={bundle}&fields[bundleIds]=identifier,name,platform")
    reg = [x for x in b.get("data", []) if x["attributes"]["identifier"] == bundle]
    print(f"bundle id {bundle}: {'registered' if reg else 'NOT registered (asc.py ensure-bundle-id, or the first archive registers it)'}")
    a = app_for(bundle)
    if not a:
        print("app record: NONE. Matt creates it (App Store Connect > Apps > + > New App). TestFlight upload needs it.")
        return
    print(f"app record: {a['attributes']['name']} (id {a['id']}, sku {a['attributes']['sku']})")
    cmd_builds(bundle, a)
    v = get(f"/v1/apps/{a['id']}/appStoreVersions?fields[appStoreVersions]=versionString,appStoreState&limit=5")
    for x in v.get("data", []):
        print(f"version {x['attributes']['versionString']}: {x['attributes']['appStoreState']}")


def cmd_builds(bundle: str, a=None) -> None:
    a = a or app_for(bundle)
    if not a:
        print("no app record, so no builds")
        return
    d = get(f"/v1/builds?filter[app]={a['id']}&sort=-uploadedDate&limit=5&fields[builds]=version,uploadedDate,processingState,expired")
    if not d["data"]:
        print("builds: none uploaded yet")
    for x in d["data"]:
        at = x["attributes"]
        print(f"build {at['version']}: {at['processingState']} uploaded {at['uploadedDate']}{' (expired)' if at.get('expired') else ''}")


# ---------------- write commands (dry run unless --apply) ----------------

def cmd_ensure_bundle(app_dir: str, apply: bool) -> None:
    _, cfg = load_app(app_dir)
    bundle = cfg["bundleId"]
    b = get(f"/v1/bundleIds?filter[identifier]={bundle}&fields[bundleIds]=identifier")
    if any(x["attributes"]["identifier"] == bundle for x in b.get("data", [])):
        print(f"bundle id {bundle} already registered")
        return
    plan(apply, f"register {bundle}", "POST", "/v1/bundleIds", {"data": {"type": "bundleIds", "attributes": {
        "identifier": bundle, "name": cfg["name"][:60], "platform": "IOS"}}})


def editable_version(app_id: str):
    v = get(f"/v1/apps/{app_id}/appStoreVersions?fields[appStoreVersions]=versionString,appStoreState&limit=10")
    for x in v.get("data", []):
        if x["attributes"]["appStoreState"] in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"):
            return x
    return None


def cmd_push_metadata(app_dir: str, apply: bool) -> None:
    app, cfg = load_app(app_dir)
    md = app / "appstore" / "metadata"
    if not (md / "en-US" / "name.txt").exists():
        sys.exit("run tools/aso.py first (appstore/metadata missing)")
    rd = lambda p: (md / p).read_text().strip()
    a = app_for(cfg["bundleId"])
    if not a:
        sys.exit("no app record yet: Matt creates it first (LAUNCH.md step 1)")
    info = get(f"/v1/apps/{a['id']}/appInfos")["data"][0]
    locs = get(f"/v1/appInfos/{info['id']}/appInfoLocalizations")["data"]
    en = next((l for l in locs if l["attributes"]["locale"] == "en-US"), None)
    attrs = {"name": rd("en-US/name.txt"), "subtitle": rd("en-US/subtitle.txt"), "privacyPolicyUrl": rd("en-US/privacy_url.txt")}
    if en:
        plan(apply, "app info: name, subtitle, privacy url", "PATCH", f"/v1/appInfoLocalizations/{en['id']}",
             {"data": {"type": "appInfoLocalizations", "id": en["id"], "attributes": attrs}})
    rel = {"primaryCategory": {"data": {"type": "appCategories", "id": rd("primary_category.txt")}}}
    if rd("secondary_category.txt"):
        rel["secondaryCategory"] = {"data": {"type": "appCategories", "id": rd("secondary_category.txt")}}
    plan(apply, "categories", "PATCH", f"/v1/appInfos/{info['id']}",
         {"data": {"type": "appInfos", "id": info["id"], "relationships": rel}})
    ages = json.loads((app / "appstore" / "age-rating.json").read_text())["apiAttributes"]
    ages = {k: v for k, v in ages.items() if v is not None}
    plan(apply, "age rating declaration", "PATCH", f"/v1/ageRatingDeclarations/{info['id']}",
         {"data": {"type": "ageRatingDeclarations", "id": info["id"], "attributes": ages}})
    v = editable_version(a["id"])
    if not v:
        if not apply:
            print(f"DRY  POST /v1/appStoreVersions  (create version {cfg['version']})")
            return
        v = call("POST", "/v1/appStoreVersions", {"data": {"type": "appStoreVersions", "attributes": {
            "platform": "IOS", "versionString": cfg["version"]}, "relationships": {"app": {"data": {"type": "apps", "id": a["id"]}}}}})["data"]
    vl = get(f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations")["data"]
    ven = next((l for l in vl if l["attributes"]["locale"] == "en-US"), None)
    vattrs = {"description": rd("en-US/description.txt"), "keywords": rd("en-US/keywords.txt"),
              "promotionalText": rd("en-US/promotional_text.txt"), "supportUrl": rd("en-US/support_url.txt"),
              "marketingUrl": rd("en-US/marketing_url.txt")}
    if ven:
        plan(apply, "version text: description, keywords, promo, urls", "PATCH", f"/v1/appStoreVersionLocalizations/{ven['id']}",
             {"data": {"type": "appStoreVersionLocalizations", "id": ven["id"], "attributes": vattrs}})
    plan(apply, "copyright", "PATCH", f"/v1/appStoreVersions/{v['id']}",
         {"data": {"type": "appStoreVersions", "id": v["id"], "attributes": {"copyright": rd("copyright.txt")}}})
    r = cfg["review"]
    rattrs = {"contactFirstName": r["contactFirstName"], "contactLastName": r["contactLastName"],
              "contactEmail": r["contactEmail"], "contactPhone": r.get("contactPhone") or None,
              "demoAccountRequired": False, "notes": (app / "appstore" / "review-notes.txt").read_text()[:4000]}
    rattrs = {k: val for k, val in rattrs.items() if val is not None}
    plan(apply, "App Review details", "POST", "/v1/appStoreReviewDetails",
         {"data": {"type": "appStoreReviewDetails", "attributes": rattrs,
                   "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": v["id"]}}}}})


PERIODS = {"P1W": "ONE_WEEK", "P1M": "ONE_MONTH", "P2M": "TWO_MONTHS", "P3M": "THREE_MONTHS", "P6M": "SIX_MONTHS", "P1Y": "ONE_YEAR"}


def usa_price_point(kind: str, item_id: str, price: str):
    path = f"/v1/{kind}/{item_id}/pricePoints?filter[territory]=USA&limit=800"
    d = get(path) if kind == "subscriptions" else get(f"/v2/inAppPurchases/{item_id}/pricePoints?filter[territory]=USA&limit=800")
    for p in d.get("data", []):
        if p["attributes"].get("customerPrice") == price:
            return p["id"]
    return None


def cmd_create_products(app_dir: str, apply: bool) -> None:
    _, cfg = load_app(app_dir)
    a = app_for(cfg["bundleId"])
    if not a:
        sys.exit("no app record yet: Matt creates it first (LAUNCH.md step 1)")
    store = cfg["store"]
    autos = [p for p in store["products"] if p["type"] == "auto"]
    group_id = None
    if autos:
        groups = get(f"/v1/apps/{a['id']}/subscriptionGroups?limit=50").get("data", [])
        g = next((x for x in groups if x["attributes"]["referenceName"] == store["groupName"]), None)
        if g:
            group_id = g["id"]
        else:
            r = plan(apply, f"subscription group {store['groupName']}", "POST", "/v1/subscriptionGroups",
                     {"data": {"type": "subscriptionGroups", "attributes": {"referenceName": store["groupName"]},
                               "relationships": {"app": {"data": {"type": "apps", "id": a["id"]}}}}})
            group_id = r.get("data", {}).get("id")
            if group_id:
                plan(apply, "group localization", "POST", "/v1/subscriptionGroupLocalizations",
                     {"data": {"type": "subscriptionGroupLocalizations", "attributes": {"locale": "en-US", "name": store["groupName"]},
                               "relationships": {"subscriptionGroup": {"data": {"type": "subscriptionGroups", "id": group_id}}}}})
    for rank, p in enumerate(autos, 1):
        r = plan(apply, f"subscription {p['id']}", "POST", "/v1/subscriptions",
                 {"data": {"type": "subscriptions", "attributes": {"name": p["name"], "productId": p["id"],
                           "subscriptionPeriod": PERIODS[p["period"]], "groupLevel": rank, "familySharable": False},
                           "relationships": {"group": {"data": {"type": "subscriptionGroups", "id": group_id or "GROUP"}}}}})
        sid = r.get("data", {}).get("id")
        if sid:
            plan(apply, "localization", "POST", "/v1/subscriptionLocalizations",
                 {"data": {"type": "subscriptionLocalizations", "attributes": {"locale": "en-US", "name": p["name"], "description": p["description"][:55]},
                           "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sid}}}}})
            pp = usa_price_point("subscriptions", sid, p["price"])
            if pp:
                plan(apply, f"USA price {p['price']}", "POST", "/v1/subscriptionPrices",
                     {"data": {"type": "subscriptionPrices", "attributes": {"preserveCurrentPrice": False},
                               "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sid}},
                                                 "subscriptionPricePoint": {"data": {"type": "subscriptionPricePoints", "id": pp}}}}})
            else:
                print(f"NOTE no USA price point equal to {p['price']}: set the price in App Store Connect")
    for p in [x for x in store["products"] if x["type"] in ("nonconsumable", "consumable")]:
        kind = "NON_CONSUMABLE" if p["type"] == "nonconsumable" else "CONSUMABLE"
        r = plan(apply, f"in-app purchase {p['id']}", "POST", "/v2/inAppPurchases",
                 {"data": {"type": "inAppPurchases", "attributes": {"name": p["name"], "productId": p["id"], "inAppPurchaseType": kind},
                           "relationships": {"app": {"data": {"type": "apps", "id": a["id"]}}}}})
        iid = r.get("data", {}).get("id")
        if iid:
            plan(apply, "localization", "POST", "/v1/inAppPurchaseLocalizations",
                 {"data": {"type": "inAppPurchaseLocalizations", "attributes": {"locale": "en-US", "name": p["name"], "description": p["description"][:55]},
                           "relationships": {"inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iid}}}}})
            print("NOTE one-time product price: set in App Store Connect (price schedule) or extend this script")


def cmd_upload_screenshots(app_dir: str, apply: bool) -> None:
    app, cfg = load_app(app_dir)
    shots = sorted((app / "appstore" / "screenshots" / "iphone-6.9").glob("*.png"))
    if not shots:
        sys.exit("no screenshots: run the screenshot tests, then tools/aso.py --shots <dir>")
    a = app_for(cfg["bundleId"])
    if not a:
        sys.exit("no app record yet: Matt creates it first (LAUNCH.md step 1)")
    v = editable_version(a["id"])
    if not v:
        sys.exit("no editable version: run push-metadata --apply first")
    loc = next(l for l in get(f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations")["data"] if l["attributes"]["locale"] == "en-US")
    sets = get(f"/v1/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets").get("data", [])
    s69 = next((s for s in sets if s["attributes"]["screenshotDisplayType"] == "APP_IPHONE_67"), None)
    if not s69:
        r = plan(apply, "screenshot set APP_IPHONE_67 (6.7/6.9 inch)", "POST", "/v1/appScreenshotSets",
                 {"data": {"type": "appScreenshotSets", "attributes": {"screenshotDisplayType": "APP_IPHONE_67"},
                           "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"]}}}}})
        s69 = r.get("data")
    for f in shots:
        data = f.read_bytes()
        r = plan(apply, f"reserve {f.name}", "POST", "/v1/appScreenshots",
                 {"data": {"type": "appScreenshots", "attributes": {"fileName": f.name, "fileSize": len(data)},
                           "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": (s69 or {}).get("id", "SET")}}}}})
        if not apply:
            continue
        shot = r["data"]
        for op in shot["attributes"]["uploadOperations"]:
            chunk = data[op["offset"]:op["offset"] + op["length"]]
            req = urllib.request.Request(op["url"], data=chunk, method=op["method"],
                                         headers={h["name"]: h["value"] for h in op["requestHeaders"]})
            urllib.request.urlopen(req, timeout=120).read()
        call("PATCH", f"/v1/appScreenshots/{shot['id']}", {"data": {"type": "appScreenshots", "id": shot["id"], "attributes": {
            "uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
        print(f"uploaded {f.name}")


def main() -> None:
    args = [a for a in sys.argv[1:] if a != "--apply"]
    apply = "--apply" in sys.argv
    if not args:
        sys.exit(__doc__)
    cmd, rest = args[0], args[1:]
    need = lambda: rest[0] if rest else sys.exit(f"{cmd} needs an argument")
    if cmd == "apps":
        cmd_apps()
    elif cmd == "status":
        cmd_status(need())
    elif cmd == "builds":
        cmd_builds(need())
    elif cmd == "ensure-bundle-id":
        cmd_ensure_bundle(need(), apply)
    elif cmd == "push-metadata":
        cmd_push_metadata(need(), apply)
    elif cmd == "create-products":
        cmd_create_products(need(), apply)
    elif cmd == "upload-screenshots":
        cmd_upload_screenshots(need(), apply)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
