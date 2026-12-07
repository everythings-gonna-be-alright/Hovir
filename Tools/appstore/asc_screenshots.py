#!/usr/bin/env python3
"""Uploads the framed screenshots (frame-shots.py) to a version's store pages, per language: the iPhone set
(APP_IPHONE_61, 1206 × 2622, from shots/final/<lang>/), the 13" iPad set (APP_IPAD_PRO_3GEN_129, 2064 × 2752,
from shots/final/ipad-13/<lang>/) and the iPhone Duo set (APP_IPHONE_DUO, 2007 × 2853, from shots/final/duo/<lang>/). en -> en-US, uk -> uk, es -> es-ES, it -> it, pt -> pt-BR and pt-PT,
fr -> fr-FR, de -> de-DE. A set that already has screenshots is left alone, unless --replace (they're deleted
first: a new version starts with the last one's).

  python3 -I Tools/appstore/asc_screenshots.py 1.5.0                      # dry run
  python3 -I Tools/appstore/asc_screenshots.py 1.5.0 --apply --replace
  python3 -I Tools/appstore/asc_screenshots.py 1.5.0 --apply --replace --only=APP_IPHONE_DUO   # one set
"""
import hashlib, importlib.util, os, sys

here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("asc", os.path.join(here, "asc_tips.py"))
asc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(asc)
call = asc.call
APPLY = "--apply" in sys.argv
REPLACE = "--replace" in sys.argv
VERSION = next((a for a in sys.argv[1:] if not a.startswith("--")), "1.5.0")
APP = "6840847847"
# display type -> the folder under shots/final its images are in
SETS = {"APP_IPHONE_61": "", "APP_IPAD_PRO_3GEN_129": "ipad-13", "APP_IPHONE_DUO": "duo"}
ONLY = next((a.split("=", 1)[1] for a in sys.argv if a.startswith("--only=")), None)
if ONLY:
    SETS = {k: v for k, v in SETS.items() if k == ONLY}
LOCALES = {"en-US": "en", "uk": "uk", "es-ES": "es", "it": "it", "pt-BR": "pt", "pt-PT": "pt", "fr-FR": "fr", "de-DE": "de"}
SCREENS = ["01-privacy", "02-listen", "05-translation", "06-keyboard", "07-history"]


def upload(set_id, path):
    data = open(path, "rb").read()
    shot = call("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots",
        "attributes": {"fileName": os.path.basename(path), "fileSize": len(data)},
        "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}}}})["data"]
    for op in shot["attributes"]["uploadOperations"]:
        call(op["method"], "", raw=data[op["offset"]:op["offset"] + op["length"]], url=op["url"],
             headers={h["name"]: h["value"] for h in op.get("requestHeaders", [])})
    call("PATCH", f"/v1/appScreenshots/{shot['id']}", {"data": {"type": "appScreenshots", "id": shot["id"],
         "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})


def main():
    print(("Applying" if APPLY else "Dry run (nothing changes; --apply to do it)") + f" for {VERSION}\n")
    vid = next(v["id"] for v in call("GET", f"/v1/apps/{APP}/appStoreVersions?limit=50")["data"]
               if v["attributes"]["versionString"] == VERSION)
    locs = {l["attributes"]["locale"]: l["id"] for l in
            call("GET", f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations?limit=50")["data"]}
    for locale, lang in LOCALES.items():
        if locale not in locs:
            print(f"{locale}: no store page for {VERSION}, skipped")
            continue
        sets = call("GET", f"/v1/appStoreVersionLocalizations/{locs[locale]}/appScreenshotSets?limit=50")["data"]
        for display, folder in SETS.items():
            # what was framed for it (the iPad has no keyboard shot)
            files = [f for f in (os.path.join(here, "shots", "final", folder, lang, s + ".png") for s in SCREENS)
                     if os.path.exists(f)]
            if not files:
                sys.exit(f"{locale} {display}: nothing framed in shots/final/{folder}/{lang} (make-shots.sh)")
            mine = next((s for s in sets if s["attributes"]["screenshotDisplayType"] == display), None)
            old = call("GET", f"/v1/appScreenshotSets/{mine['id']}/appScreenshots?limit=20")["data"] if mine else []
            if old and not REPLACE:
                print(f"{locale} {display}: has {len(old)} of its own, left alone (--replace to swap them)")
                continue
            print(f"{locale} {display}: " + ("" if not old else f"{len(old)} " + ("deleted, " if APPLY else "would go, "))
                  + ("uploading" if APPLY else "would upload") + f" {len(files)} ({lang})")
            if not APPLY:
                continue
            for o in old:
                call("DELETE", f"/v1/appScreenshots/{o['id']}")
            if not mine:
                mine = call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets",
                    "attributes": {"screenshotDisplayType": display},
                    "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations",
                                                                                "id": locs[locale]}}}}})["data"]
            for f in files:
                upload(mine["id"], f)
                print(f"  + {os.path.basename(f)}")


if __name__ == "__main__":
    main()
