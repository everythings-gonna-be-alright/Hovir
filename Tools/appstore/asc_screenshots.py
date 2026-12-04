#!/usr/bin/env python3
"""Uploads the framed screenshots (frame-shots.py) to a version's store pages, one set of five per language:
es -> es-ES, it -> it, pt -> pt-BR and pt-PT, fr -> fr-FR, de -> de-DE. A page that already has screenshots of
its own is left alone (English and Ukrainian keep theirs).

  python3 -I Tools/appstore/asc_screenshots.py 1.4.0            # dry run
  python3 -I Tools/appstore/asc_screenshots.py 1.4.0 --apply
"""
import hashlib, importlib.util, os, sys

here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("asc", os.path.join(here, "asc_tips.py"))
asc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(asc)
call = asc.call
APPLY = "--apply" in sys.argv
VERSION = next((a for a in sys.argv[1:] if not a.startswith("--")), "1.4.0")
APP = "6840847847"
DISPLAY = "APP_IPHONE_61"  # the type English and Ukrainian use (1206 × 2622)
LOCALES = {"es-ES": "es", "it": "it", "pt-BR": "pt", "pt-PT": "pt", "fr-FR": "fr", "de-DE": "de"}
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
        mine = next((s for s in sets if s["attributes"]["screenshotDisplayType"] == DISPLAY), None)
        if mine and call("GET", f"/v1/appScreenshotSets/{mine['id']}/appScreenshots?limit=10")["data"]:
            print(f"{locale}: has its own screenshots, left alone")
            continue
        files = [os.path.join(here, "shots", "final", lang, s + ".png") for s in SCREENS]
        missing = [f for f in files if not os.path.exists(f)]
        if missing:
            sys.exit(f"{locale}: missing {missing[0]} (frame-shots.py {lang})")
        print(f"{locale}: " + ("uploading" if APPLY else "would upload") + f" {len(files)} ({lang})")
        if not APPLY:
            continue
        if not mine:
            mine = call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets",
                "attributes": {"screenshotDisplayType": DISPLAY},
                "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations",
                                                                            "id": locs[locale]}}}}})["data"]
        for f in files:
            upload(mine["id"], f)
            print(f"  + {os.path.basename(f)}")


if __name__ == "__main__":
    main()
