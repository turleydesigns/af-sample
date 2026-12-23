#!/usr/bin/env python3
"""Generate ios/StoreKit/Products.storekit (local StoreKit testing, no Apple ID) from app.json "store".

Usage: gen-storekit.py [app_dir]     (default: the current directory)
Product types in app.json: auto (auto-renewable, needs "period"), nonconsumable, consumable, nonrenewing.
Never use an em dash (U+2014) in this file.
"""
import json
import sys
import zlib
from pathlib import Path


def _id(seed: str, n: int = 8) -> str:
    return str(zlib.crc32(seed.encode()) % (10 ** n)).zfill(n)


def build(cfg: dict) -> dict:
    store = cfg["store"]
    products, nonrenewing, subs = [], [], []
    group_id = _id(cfg["bundleId"] + ".group")
    for i, p in enumerate(store["products"]):
        loc = [{"description": p["description"], "displayName": p["name"], "locale": "en_US"}]
        base = {
            "displayPrice": p["price"],
            "familyShareable": False,
            "internalID": _id(p["id"], 10),
            "localizations": loc,
            "productID": p["id"],
            "referenceName": p["name"],
        }
        t = p["type"]
        if t == "auto":
            if not p.get("period"):
                raise SystemExit(f"product {p['id']}: type auto needs a period (P1W, P1M, P3M, P6M, P1Y)")
            subs.append({**base, "adHocOffers": [], "codeOffers": [], "groupNumber": i + 1,
                         "introductoryOffer": None, "recurringSubscriptionPeriod": p["period"],
                         "subscriptionGroupID": group_id, "type": "RecurringSubscription"})
        elif t == "nonconsumable":
            products.append({**base, "type": "NonConsumable"})
        elif t == "consumable":
            products.append({**base, "type": "Consumable"})
        elif t == "nonrenewing":
            nonrenewing.append({**base, "type": "NonRenewingSubscription"})
        else:
            raise SystemExit(f"product {p['id']}: unknown type {t}")
    return {
        "identifier": _id(cfg["bundleId"]),
        "nonRenewingSubscriptions": nonrenewing,
        "products": products,
        "settings": {"_developerTeamID": cfg.get("teamId", ""), "_locale": "en_US", "_storefront": "USA"},
        "subscriptionGroups": ([{"id": group_id, "localizations": [], "name": store.get("groupName", "Pro"),
                                 "subscriptions": subs}] if subs else []),
        "version": {"major": 3, "minor": 0},
    }


def main() -> None:
    app = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    cfg = json.loads((app / "app.json").read_text())
    out = app / "ios" / "StoreKit" / "Products.storekit"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(build(cfg), indent=2) + "\n")
    print(f"wrote {out} ({len(cfg['store']['products'])} products)")


if __name__ == "__main__":
    main()
