#!/usr/bin/env python3
"""App Store metadata generator for a stamped iOS app. Reads app.json, writes appstore/.

Usage:
  aso.py [app_dir]                         validate + write metadata, privacy labels, age rating, review notes
  aso.py [app_dir] --shots <raw_dir>       also frame the simulator screenshots (from ScreenshotTests)
                                           into the required sizes with the captions from app.json

Writes (appstore/):
  metadata/en-US/{name,subtitle,keywords,description,promotional_text,support_url,marketing_url,
                  privacy_url,release_notes}.txt   (fastlane deliver layout, also what tools/asc.py pushes)
  metadata/{primary_category,secondary_category,copyright}.txt
  privacy-labels.json      App Privacy answers (the API cannot set them: Matt pastes from this)
  age-rating.json          ageRatingDeclaration attributes for the API + the plain answers
  review-notes.txt         App Review notes and contact
  screenshots/iphone-6.9/  1320 x 2868 (required set; Apple scales it down for smaller iPhones)
  screenshots/iphone-6.5/  1284 x 2778 (optional legacy set, same frames)
  report.txt               every limit check, PASS or FAIL
Exit 1 when a hard App Store limit fails. Never use an em dash (U+2014) in this file.
"""
import argparse
import json
import sys
import textwrap
from pathlib import Path

LIMITS = {"title": 30, "subtitle": 30, "keywords": 100, "promotionalText": 170, "description": 4000}
SIZES = {"iphone-6.9": (1320, 2868), "iphone-6.5": (1284, 2778)}
RAW_OK = {(1320, 2868), (1290, 2796), (1284, 2778), (1242, 2688)}

PRIVACY_TYPES = {
    "PRODUCT_INTERACTION": ("Usage Data", "Product Interaction"),
    "DEVICE_ID": ("Identifiers", "Device ID"),
    "USER_ID": ("Identifiers", "User ID"),
    "PURCHASE_HISTORY": ("Purchases", "Purchase History"),
    "EMAIL_ADDRESS": ("Contact Info", "Email Address"),
    "NAME": ("Contact Info", "Name"),
    "CRASH_DATA": ("Diagnostics", "Crash Data"),
    "PERFORMANCE_DATA": ("Diagnostics", "Performance Data"),
    "COARSE_LOCATION": ("Location", "Coarse Location"),
    "PRECISE_LOCATION": ("Location", "Precise Location"),
    "OTHER_USER_CONTENT": ("User Content", "Other User Content"),
    "PHOTOS_OR_VIDEOS": ("User Content", "Photos or Videos"),
    "HEALTH": ("Health and Fitness", "Health"),
    "FITNESS": ("Health and Fitness", "Fitness"),
}
PURPOSES = {
    "APP_FUNCTIONALITY": "App Functionality", "ANALYTICS": "Analytics", "PRODUCT_PERSONALIZATION": "Product Personalization",
    "DEVELOPERS_ADVERTISING": "Developer's Advertising or Marketing", "THIRD_PARTY_ADVERTISING": "Third-Party Advertising",
    "OTHER_PURPOSES": "Other Purposes",
}
# ageRatingDeclaration attributes that have been stable in the App Store Connect API for years
AGE_LEVELS = ["alcoholTobaccoOrDrugUseOrReferences", "contests", "gamblingSimulated", "horrorOrFearThemes",
              "matureOrSuggestiveThemes", "medicalOrTreatmentInformation", "profanityOrCrudeHumor",
              "sexualContentGraphicAndNudity", "sexualContentOrNudity", "violenceCartoonOrFantasy",
              "violenceRealistic", "violenceRealisticProlongedGraphicOrSadistic"]


def check(report: list, label: str, ok: bool, detail: str) -> bool:
    report.append(f"{'PASS' if ok else 'FAIL'}  {label}: {detail}")
    return ok


def validate(cfg: dict, report: list) -> bool:
    a = cfg["aso"]
    ok = True
    for k, lim in LIMITS.items():
        v = a.get(k, "")
        ok &= check(report, k, 0 < len(v) <= lim, f"{len(v)}/{lim} chars")
    kw = a["keywords"]
    ok &= check(report, "keywords format", ", " not in kw and not kw.startswith(","), "comma separated, no spaces after commas")
    words = {w.lower() for w in a["title"].split() + a["subtitle"].split()}
    dup = [k for k in kw.split(",") if k.strip().lower() in words]
    check(report, "keywords not repeating title/subtitle words (advice)", not dup, ", ".join(dup) or "none")
    for k in ("title", "subtitle", "description", "keywords"):
        ok &= check(report, f"{k} has no template token", "__" not in a.get(k, ""), "")
        ok &= check(report, f"{k} has no em dash", chr(0x2014) not in a.get(k, ""), "")
    for k in ("privacy", "support", "terms"):
        ok &= check(report, f"{k} url https", cfg["urls"][k].startswith("https://"), cfg["urls"][k])
    return bool(ok)


def write_metadata(cfg: dict, out: Path) -> None:
    a = cfg["aso"]
    en = out / "metadata" / "en-US"
    en.mkdir(parents=True, exist_ok=True)
    files = {"name": a["title"], "subtitle": a["subtitle"], "keywords": a["keywords"], "description": a["description"],
             "promotional_text": a.get("promotionalText", ""), "support_url": cfg["urls"]["support"],
             "marketing_url": cfg["urls"]["site"], "privacy_url": cfg["urls"]["privacy"],
             "release_notes": a.get("releaseNotes", "First release.")}
    for k, v in files.items():
        (en / f"{k}.txt").write_text(v.strip() + "\n")
    meta = out / "metadata"
    (meta / "primary_category.txt").write_text(a["primaryCategory"] + "\n")
    (meta / "secondary_category.txt").write_text(a.get("secondaryCategory", "") + "\n")
    (meta / "copyright.txt").write_text(a["copyright"] + "\n")


def privacy_labels(cfg: dict) -> dict:
    p = cfg["privacy"]
    rows = []
    for c in p["collected"]:
        cat, name = PRIVACY_TYPES.get(c["type"], ("Other Data", c["type"]))
        rows.append({"category": cat, "dataType": name, "linkedToUser": c["linked"], "usedForTracking": c["tracking"],
                     "purposes": [PURPOSES.get(x, x) for x in c["purposes"]]})
    return {
        "app": cfg["name"],
        "doYouCollectData": bool(rows),
        "tracking": p.get("tracking", False),
        "dataTypes": rows,
        "howToEnter": "App Store Connect > the app > App Privacy > Get Started: answer Yes to collecting data, tick each dataType, then for each: the purposes listed, Linked to user = linkedToUser, Tracking = usedForTracking. Publish.",
        "privacyPolicyUrl": cfg["urls"]["privacy"],
    }


def age_rating(cfg: dict) -> dict:
    ar = cfg.get("ageRating", {})
    api = {k: ar.get(k, "NONE") for k in AGE_LEVELS}
    api.update({"gambling": bool(ar.get("gambling", False)), "unrestrictedWebAccess": bool(ar.get("webAccess", False)),
                "kidsAgeBand": None})
    plain = [
        "Every content descriptor (violence, sexual content, profanity, horror, drugs, gambling, contests, medical): None",
        f"Unrestricted web access: {'Yes' if ar.get('webAccess') else 'No'}",
        f"User-generated content shared with others: {'Yes' if ar.get('userGeneratedContentShared') else 'No'}",
        "Messaging or chat between users: No",
        "Advertising: No",
        f"AI-generated content or chatbot features: {'Yes' if ar.get('usesAI') else 'No'}",
        "Health or wellness topics: " + ("Yes" if ar.get("health") else "No"),
        "Expected result: 4+ (unless any answer above is Yes)",
    ]
    return {"apiAttributes": api, "answersForTheForm": plain}


def review_notes(cfg: dict) -> str:
    r = cfg["review"]
    return textwrap.dedent(f"""\
        App Review notes for {cfg['name']} ({cfg['bundleId']})

        {r['notes']}

        Contact: {r['contactFirstName']} {r['contactLastName']}, {r['contactEmail']}{', ' + r['contactPhone'] if r.get('contactPhone') else ''}
        Sign-in required: No
        Privacy policy: {cfg['urls']['privacy']}
        Support: {cfg['urls']['support']}
        """)


def frame_shots(cfg: dict, raw: Path, out: Path, report: list) -> int:
    from PIL import Image, ImageDraw, ImageFont
    fonts = ["/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", "/System/Library/Fonts/Supplemental/Arial Bold.ttf"]
    fpath = next((f for f in fonts if Path(f).exists()), None)

    def hex_rgb(h: str) -> tuple:
        h = h.lstrip("#")
        return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))

    bg, accent = hex_rgb(cfg["brand"]["background"]), hex_rgb(cfg["brand"]["color"])
    n = 0
    for i, s in enumerate(cfg["aso"]["screenshots"], 1):
        src = raw / f"{s['test']}.png"
        if not src.exists():
            check(report, f"screenshot {s['test']}", False, f"missing {src}")
            continue
        shot = Image.open(src).convert("RGB")
        check(report, f"raw {s['test']} size", shot.size in RAW_OK, f"{shot.size[0]}x{shot.size[1]}")
        for folder, (W, H) in SIZES.items():
            canvas = Image.new("RGB", (W, H), bg)
            d = ImageDraw.Draw(canvas)
            d.rectangle([0, 0, W, int(H * 0.012)], fill=accent)
            fsize = int(W * 0.075)
            font = ImageFont.truetype(fpath, fsize) if fpath else ImageFont.load_default(size=fsize)
            lines = textwrap.wrap(s["caption"], width=18)[:3]
            y = int(H * 0.06)
            for line in lines:
                d.text((W / 2, y), line, font=font, fill=(255, 255, 255), anchor="ma")
                y += int(fsize * 1.18)
            top = y + int(H * 0.03)
            avail_h = H - top - int(H * 0.03)
            scale = min(W * 0.84 / shot.width, avail_h / shot.height)
            sw, sh = int(shot.width * scale), int(shot.height * scale)
            small = shot.resize((sw, sh), Image.LANCZOS)
            mask = Image.new("L", (sw, sh), 0)
            ImageDraw.Draw(mask).rounded_rectangle([0, 0, sw - 1, sh - 1], radius=int(sw * 0.09), fill=255)
            x = (W - sw) // 2
            border = int(W * 0.012)
            d.rounded_rectangle([x - border, top - border, x + sw + border, top + sh + border], radius=int(sw * 0.1),
                                fill=(20, 20, 24))
            canvas.paste(small, (x, top), mask)
            dest = out / "screenshots" / folder
            dest.mkdir(parents=True, exist_ok=True)
            canvas.save(dest / f"{i:02d}-{s['test']}.png", optimize=True)
            check(report, f"{folder}/{i:02d} size", canvas.size == (W, H), f"{W}x{H}")
        n += 1
    return n


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("app_dir", nargs="?", default=".")
    ap.add_argument("--shots")
    a = ap.parse_args()
    app = Path(a.app_dir).resolve()
    cfg = json.loads((app / "app.json").read_text())
    out = app / "appstore"
    out.mkdir(exist_ok=True)
    report: list = []
    ok = validate(cfg, report)
    write_metadata(cfg, out)
    (out / "privacy-labels.json").write_text(json.dumps(privacy_labels(cfg), indent=2) + "\n")
    (out / "age-rating.json").write_text(json.dumps(age_rating(cfg), indent=2) + "\n")
    (out / "review-notes.txt").write_text(review_notes(cfg))
    if a.shots:
        n = frame_shots(cfg, Path(a.shots), out, report)
        ok &= check(report, "screenshots framed", n == len(cfg["aso"]["screenshots"]), f"{n}/{len(cfg['aso']['screenshots'])}")
    (out / "report.txt").write_text("\n".join(report) + "\n")
    print("\n".join(report))
    print(f"\n{'OK' if ok else 'FAILED'}: metadata in {out}")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
