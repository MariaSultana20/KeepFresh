#!/usr/bin/env python3
"""Download a generic picture for every product in data/item-catalog.json
and bundle it into the app's asset catalog.

Sources, in order:
  1. data/image-overrides.json  - hand-picked fixes (see "Overrides" below)
  2. TheMealDB ingredient images - food categories only; plain item on a
     transparent background, 200px "-small" variant
  3. Pixabay photo search         - everything else; results with people in
     their tags are skipped

Outputs:
  KeepFresh/Resources/Assets.xcassets/Items/<id>.imageset  (one per image)
  KeepFresh/Resources/Assets.xcassets/ItemCatalog.dataset  (catalog the app reads)
  data/image-credits.json                                  (source + license per image)
  build/item-images-review.html                            (contact sheet to eyeball results)

Pixabay needs a free API key (https://pixabay.com/api/docs/). Provide it as
the PIXABAY_API_KEY environment variable or in scripts/.pixabay-key (that
file is gitignored). The key is only used here, never shipped in the app.

Already-downloaded images are kept, so re-runs only fetch what's missing.
  --refresh ID [ID ...]  re-download specific items (e.g. after an override)
  --refresh-all          re-download everything
  --no-pixabay           only use overrides + TheMealDB

Overrides (data/image-overrides.json), keyed by item id:
  {"sausages": {"mealdb": "Sausages"}}             force a TheMealDB ingredient
  {"butter": {"source": "pixabay"}}                use Pixabay instead of TheMealDB
  {"shampoo": {"pixabay_query": "shampoo bottle"}} change the Pixabay search (implies Pixabay)
  {"shampoo": {"pixabay_id": 1234567}}             pin one Pixabay image
  {"cola": {"skip": true}}                         no image; app shows category icon
"""
from __future__ import annotations

import argparse
import base64
import html
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "data/item-catalog.json"
OVERRIDES = ROOT / "data/image-overrides.json"
CREDITS = ROOT / "data/image-credits.json"
ASSETS = ROOT / "KeepFresh/Resources/Assets.xcassets"
ITEMS_DIR = ASSETS / "Items"
DATASET_DIR = ASSETS / "ItemCatalog.dataset"
REVIEW = ROOT / "build/item-images-review.html"
KEY_FILE = ROOT / "scripts/.pixabay-key"

USER_AGENT = "KeepFresh-asset-script/1.0"
TARGET_PX = 200
FOOD_CATEGORIES = {"Dairy", "Bakery", "Meat & Seafood", "Frozen", "Beverages", "Pantry", "Snacks"}
# Pixabay results whose tags contain any of these are skipped: the goal is
# the product alone, not someone holding or using it.
PEOPLE_TAGS = {
    "woman", "women", "man", "men", "girl", "boy", "person", "people", "child",
    "children", "kid", "infant", "toddler", "hand", "hands", "face", "model",
    "portrait", "lady", "female", "male", "human", "lips", "eye", "eyes",
    "finger", "fingers", "smile",
}


def get(url: str, attempts: int = 6) -> bytes:
    """GET with retries: waits out rate limits (HTTP 429, honouring the
    reset/Retry-After headers) and brief network drops instead of failing
    every remaining item."""
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    for attempt in range(1, attempts + 1):
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                return resp.read()
        except urllib.error.HTTPError as exc:
            if exc.code not in (429, 500, 502, 503, 504) or attempt == attempts:
                raise
            wait = exc.headers.get("X-RateLimit-Reset") or exc.headers.get("Retry-After")
            delay = max(float(wait) if wait else 0, 15 * attempt)
        except urllib.error.URLError:
            if attempt == attempts:
                raise
            delay = 10 * attempt
        print(f"    waiting {delay:.0f}s before retrying…", file=sys.stderr, flush=True)
        time.sleep(delay)
    raise AssertionError("unreachable")


def get_json(url: str):
    return json.loads(get(url))


def variants(text: str) -> set[str]:
    """Lower-cased spellings to try: as typed, plus naive singular/plural."""
    t = re.sub(r"\s+", " ", text.strip().lower())
    out = {t}
    if t.endswith("ies"):
        out.add(t[:-3] + "y")
    if t.endswith("es"):
        out.add(t[:-2])
    if t.endswith("s"):
        out.add(t[:-1])
    else:
        out.update({t + "s", t + "es"})
    return out


# ---------------------------------------------------------------- TheMealDB

def mealdb_index() -> dict[str, str]:
    data = get_json("https://www.themealdb.com/api/json/v1/1/list.php?i=list")
    return {m["strIngredient"].strip().lower(): m["strIngredient"].strip() for m in data["meals"]}


def mealdb_match(item: dict, index: dict[str, str]) -> str | None:
    # Exact name first, then synonyms in the order the catalog lists them.
    for term in [item["name"], *item["synonyms"]]:
        for v in variants(term):
            if v in index:
                return index[v]
    return None


def mealdb_fetch(name: str):
    slug = urllib.parse.quote(name.replace(" ", "_"))
    url = f"https://www.themealdb.com/images/ingredients/{slug}-small.png"
    return get(url), ".png", {
        "source": "TheMealDB",
        "title": name,
        "url": url,
        "page": "https://www.themealdb.com",
        "license": "TheMealDB terms of use (app store release requires a supporter key; credit TheMealDB)",
    }


# ------------------------------------------------------------------ Pixabay

def pixabay_key() -> str | None:
    key = os.environ.get("PIXABAY_API_KEY")
    if not key and KEY_FILE.exists():
        key = KEY_FILE.read_text().strip()
    return key or None


def pixabay_search(key: str, query: str, **extra) -> list[dict]:
    params = {"key": key, "q": query, "image_type": "photo", "safesearch": "true",
              "per_page": 50, "order": "popular", **extra}
    data = get_json("https://pixabay.com/api/?" + urllib.parse.urlencode(params))
    time.sleep(1.5)  # stay well under Pixabay's 100 requests/minute
    return data.get("hits", [])


STOPWORDS = {"of", "and", "the", "a", "with", "for", "in"}
# Photos tagged with a brand are skipped: the app shows generic products,
# and logos are a trademark risk. Not exhaustive; the review page catches
# the rest.
BRAND_TAGS = {
    "coca cola", "coca-cola", "coke", "pepsi", "fanta", "sprite", "red bull", "nutella", "heinz",
    "kellogg", "kelloggs", "nestle", "starbucks", "lipton", "oreo", "kitkat", "kit kat", "haribo",
    "pringles", "lays", "doritos", "colgate", "dove", "nivea", "loreal", "l'oreal", "maybelline",
    "gillette", "pampers", "huggies", "tylenol", "advil", "nurofen", "vaseline", "johnson",
}


def stem(word: str) -> str:
    """Crude singular form so "goats"/"goat" and "berries"/"berry" compare equal."""
    if word.endswith("ies") and len(word) > 4:
        return word[:-3] + "y"
    if word.endswith("es") and len(word) > 4 and word[-3] in "sxz":
        return word[:-2]
    if word.endswith("s") and not word.endswith("ss") and len(word) > 3:
        return word[:-1]
    return word


def key_words(text: str) -> set[str]:
    return {stem(w) for w in re.findall(r"[a-z]+", text.lower()) if w not in STOPWORDS}


def pixabay_pick(hits: list[dict], item: dict, query: str) -> dict | None:
    """Best hit whose tags cover every word of the product name (or of one
    synonym, or of the custom query), or None. A wrong picture is worse
    than the category icon, so nothing is returned rather than a guess."""
    phrases = [key_words(t) for t in [item["name"], *item["synonyms"], query]]
    phrases = [p for p in phrases if p]
    vocabulary = set().union(*phrases)
    best, best_score = None, 0.0
    for rank, hit in enumerate(hits):
        tags = [t.strip().lower() for t in hit.get("tags", "").split(",") if t.strip()]
        tag_words = {stem(w) for t in tags for w in t.split()}
        if {w for t in tags for w in t.split()} & PEOPLE_TAGS or set(tags) & BRAND_TAGS:
            continue
        if not any(p <= tag_words for p in phrases):
            continue
        # Share of tag words that are about this product: "salami, sausage"
        # beats "pizza, salami, food".
        precision = len(tag_words & vocabulary) / len(tag_words)
        first_tag = key_words(tags[0]) if tags else set()
        score = (precision * 10
                 + (4 if first_tag and first_tag <= vocabulary else 0)
                 + (3 if tag_words & {"isolated", "white", "background", "cutout"} else 0)
                 - rank * 0.05)  # tie-break toward Pixabay's own ordering
        if score > best_score:
            best, best_score = hit, score
    return best


def pixabay_fetch(key: str, item: dict, override: dict):
    if "pixabay_id" in override:
        hits = pixabay_search(key, "", id=override["pixabay_id"])
        hit = hits[0] if hits else None
    else:
        query = override.get("pixabay_query") or item["name"]
        extra = {"category": "food"} if item["category"] in FOOD_CATEGORIES else {}
        # Pool a cut-out search with a plain one and pick from both.
        hits = pixabay_search(key, f"{query} isolated", **extra) + pixabay_search(key, query, **extra)
        hit = pixabay_pick(hits, item, query)
    if not hit:
        return None
    # webformatURL (pixabay.com/get/...) throttles scripted downloads hard;
    # the same 640px picture is on the CDN under the preview URL's path.
    url = re.sub(r"_150(\.\w+)$", r"_640\1", hit["previewURL"])
    if url == hit["previewURL"]:
        url = hit["webformatURL"]
    return get(url), ".jpg", {
        "source": "Pixabay",
        "title": hit.get("tags", ""),
        "url": url,
        "page": hit.get("pageURL", ""),
        "author": hit.get("user", ""),
        "pixabay_id": hit.get("id"),
        "license": "Pixabay Content License",
    }


# ------------------------------------------------------------------- assets

def write_imageset(item_id: str, data: bytes, ext: str) -> None:
    set_dir = ITEMS_DIR / f"{item_id}.imageset"
    if set_dir.exists():
        shutil.rmtree(set_dir)
    set_dir.mkdir(parents=True)
    with tempfile.TemporaryDirectory() as tmp:
        src = Path(tmp) / f"src{ext}"
        src.write_bytes(data)
        out = set_dir / f"{item_id}{ext}"
        # Resize with macOS's built-in sips. TheMealDB PNGs are already square
        # with a transparent background: fit them in TARGET_PX. Pixabay photos
        # are usually landscape: scale the short side to TARGET_PX and crop
        # the centre to a square, so they fill the app's square thumbnail.
        if ext == ".jpg":
            info = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", str(src)],
                                  check=True, capture_output=True, text=True).stdout
            w, h = (int(re.search(rf"{k}: (\d+)", info).group(1)) for k in ("pixelWidth", "pixelHeight"))
            resample = ["--resampleHeight", str(TARGET_PX)] if w >= h else ["--resampleWidth", str(TARGET_PX)]
            args = ["sips", "-s", "format", "jpeg", "-s", "formatOptions", "80", *resample,
                    "-c", str(TARGET_PX), str(TARGET_PX), str(src), "--out", str(out)]
        else:
            args = ["sips", "-Z", str(TARGET_PX), str(src), "--out", str(out)]
        subprocess.run(args, check=True, capture_output=True)
    (set_dir / "Contents.json").write_text(json.dumps({
        # 200px as @3x: sharp up to ~66pt, comfortably above the row and
        # detail-screen thumbnail sizes.
        "images": [{"filename": f"{item_id}{ext}", "idiom": "universal", "scale": "3x"}],
        "info": {"author": "xcode", "version": 1},
    }, indent=2) + "\n")


def write_folder_contents(path: Path, namespace: bool) -> None:
    path.mkdir(parents=True, exist_ok=True)
    body = {"info": {"author": "xcode", "version": 1}}
    if namespace:
        body["properties"] = {"provides-namespace": True}
    (path / "Contents.json").write_text(json.dumps(body, indent=2) + "\n")


def write_dataset(items: list[dict], credits: dict) -> None:
    DATASET_DIR.mkdir(parents=True, exist_ok=True)
    bundled = [{
        "id": i["id"], "name": i["name"], "category": i["category"], "synonyms": i["synonyms"],
        "image": f"Items/{i['id']}" if i["id"] in credits else None,
        # Days it lasts once opened; only set for food that spoils after opening.
        **({"openedDays": i["openedDays"]} if "openedDays" in i else {}),
    } for i in items]
    (DATASET_DIR / "ItemCatalog.json").write_text(json.dumps({"items": bundled}, indent=1, ensure_ascii=False) + "\n")
    (DATASET_DIR / "Contents.json").write_text(json.dumps({
        "data": [{"filename": "ItemCatalog.json", "idiom": "universal", "universal-type-identifier": "public.json"}],
        "info": {"author": "xcode", "version": 1},
    }, indent=2) + "\n")


def write_review(items: list[dict], credits: dict) -> None:
    REVIEW.parent.mkdir(parents=True, exist_ok=True)
    cards = []
    for i in items:
        c = credits.get(i["id"])
        if c:
            files = list((ITEMS_DIR / f"{i['id']}.imageset").glob(f"{i['id']}.*"))
            # Embedded as data URIs so the page is self-contained.
            img = (f'<img src="data:image/{files[0].suffix[1:].replace("jpg", "jpeg")};base64,'
                   f'{base64.b64encode(files[0].read_bytes()).decode()}">') if files else ""
            meta = f'{html.escape(c["source"])} · <a href="{html.escape(c.get("page") or c["url"])}">page</a>'
        else:
            img, meta = '<div class="none">no image</div>', "category icon"
        cards.append(f'<figure>{img}<figcaption><b>{html.escape(i["name"])}</b><br>'
                     f'<code>{i["id"]}</code> · {html.escape(i["category"])}<br>{meta}</figcaption></figure>')
    REVIEW.write_text(f"""<!DOCTYPE html><meta charset="utf-8"><title>Item images review</title>
<style>body{{font:13px -apple-system,sans-serif;margin:20px}}main{{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:12px}}
figure{{margin:0;padding:8px;border:1px solid #ddd;border-radius:10px;text-align:center}}img,.none{{width:120px;height:120px;object-fit:contain}}
.none{{display:flex;align-items:center;justify-content:center;margin:auto;background:#f3f3f3;color:#888;border-radius:8px}}</style>
<h1>Item images ({len(credits)}/{len(items)})</h1>
<p>Fix a bad pick in data/image-overrides.json, then run: scripts/fetch-item-images.py --refresh ID</p>
<main>{''.join(cards)}</main>""")


# --------------------------------------------------------------------- main

def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--refresh", nargs="*", default=[], metavar="ID")
    ap.add_argument("--refresh-all", action="store_true")
    ap.add_argument("--no-pixabay", action="store_true")
    args = ap.parse_args()

    items = json.loads(CATALOG.read_text())["items"]
    ids = {i["id"] for i in items}
    overrides = json.loads(OVERRIDES.read_text()) if OVERRIDES.exists() else {}
    credits = json.loads(CREDITS.read_text()) if CREDITS.exists() else {}
    unknown = (set(args.refresh) | set(overrides)) - ids
    if unknown:
        print(f"Unknown item ids: {', '.join(sorted(unknown))}", file=sys.stderr)
        return 2

    key = None if args.no_pixabay else pixabay_key()
    if not args.no_pixabay and not key:
        print("No Pixabay key (PIXABAY_API_KEY or scripts/.pixabay-key): only TheMealDB will be used.", file=sys.stderr)

    write_folder_contents(ITEMS_DIR, namespace=True)
    index = mealdb_index()
    counts = {"TheMealDB": 0, "Pixabay": 0, "kept": 0, "missing": 0, "skipped": 0}
    missing = []

    for item in items:
        iid = item["id"]
        override = overrides.get(iid, {})
        refresh = args.refresh_all or iid in args.refresh
        has_files = (ITEMS_DIR / f"{iid}.imageset").exists()
        if override.get("skip"):
            credits.pop(iid, None)
            shutil.rmtree(ITEMS_DIR / f"{iid}.imageset", ignore_errors=True)
            counts["skipped"] += 1
            continue
        wants_pixabay = override.get("source") == "pixabay" or "pixabay_query" in override or "pixabay_id" in override
        credit = credits.get(iid, {})
        # An override that no longer matches the image on disk forces a
        # re-fetch, and the old image is dropped if no replacement is found
        # (e.g. a branded TheMealDB pack switched to Pixabay).
        stale = bool(credit) and (
            (wants_pixabay and credit.get("source") != "Pixabay")
            or ("pixabay_id" in override and credit.get("pixabay_id") != override["pixabay_id"])
            or ("mealdb" in override and credit.get("title") != override["mealdb"])
        )
        if credit and has_files and not refresh and not stale:
            counts["kept"] += 1
            continue

        result = None
        try:
            mealdb_name = override.get("mealdb")
            if not mealdb_name and not wants_pixabay and item["category"] in FOOD_CATEGORIES:
                mealdb_name = mealdb_match(item, index)
            if mealdb_name:
                result = mealdb_fetch(mealdb_name)
            elif key:
                result = pixabay_fetch(key, item, override)
        except Exception as exc:  # one bad item shouldn't stop the batch
            print(f"  ! {iid}: {exc}", file=sys.stderr)

        if result:
            data, ext, credit = result
            write_imageset(iid, data, ext)
            credits[iid] = credit
            counts[credit["source"]] += 1
            print(f"  {credit['source']:<9} {iid}")
        else:
            missing.append(iid)
            counts["missing"] += 1
            # Keep a previous image on a failed refresh, unless it's the one
            # the override asked to replace.
            if stale or not has_files:
                credits.pop(iid, None)
                shutil.rmtree(ITEMS_DIR / f"{iid}.imageset", ignore_errors=True)

    # Drop images that aren't credited: items removed from the catalog, or
    # leftovers from an interrupted run that the bundled catalog won't use.
    for set_dir in ITEMS_DIR.glob("*.imageset"):
        if set_dir.stem not in ids or set_dir.stem not in credits:
            shutil.rmtree(set_dir)
    credits = {k: credits[k] for k in sorted(credits) if k in ids}

    CREDITS.write_text(json.dumps(credits, indent=2, ensure_ascii=False) + "\n")
    write_dataset(items, credits)
    write_review(items, credits)

    print(f"\nTheMealDB {counts['TheMealDB']} · Pixabay {counts['Pixabay']} · kept {counts['kept']} · "
          f"skipped {counts['skipped']} · missing {counts['missing']}")
    if missing:
        print("No image (app shows the category icon): " + ", ".join(missing))
    print(f"Review: {REVIEW}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
