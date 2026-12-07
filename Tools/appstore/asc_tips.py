#!/usr/bin/env python3
"""Sets up Hovir's three tips (consumable In-App Purchases) in App Store Connect through its API: the products,
their names and descriptions in the app's 7 languages, US prices (other countries derived by Apple), availability
everywhere, review notes, the review screenshot, and each tip's image (tip-small/medium/large.jpg, drawn by
tip-images.swift; one that differs from the store's replaces it).

  python3 -I Tools/appstore/asc_tips.py            # dry run: reads the account, prints what it would do
  python3 -I Tools/appstore/asc_tips.py --apply    # does it (skips what's already there)
  python3 -I Tools/appstore/asc_tips.py --images [--apply]   # only the tips' images

Needs an App Store Connect API key (App Manager): ASC_KEY_ID, ASC_ISSUER_ID and the .p8 in
~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8 (never committed). Standard library + openssl only.
What the API can't do stays manual: the Paid Apps agreement (bank, tax), and submitting the tips with a version.
"""
import base64, hashlib, json, os, subprocess, sys, time

BUNDLE_ID = "com.mju5bgnrys.hovir"
KEY_ID = os.environ.get("ASC_KEY_ID", "Q56LBSL7BT")
ISSUER = os.environ.get("ASC_ISSUER_ID", "49420169-2d16-4bb5-be59-fd850fa4453c")
KEY = os.path.expanduser(f"~/.appstoreconnect/private_keys/AuthKey_{KEY_ID}.p8")
SCREENSHOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "tips-review.png")
API = "https://api.appstoreconnect.apple.com"
APPLY = "--apply" in sys.argv
ONLY_IMAGES = "--images" in sys.argv

REVIEW_NOTE = ("Optional tip to support the developer. A consumable that unlocks no content or features "
               "(App Review Guideline 3.1.1). Find it in Settings > Support Hovir.")

# product id, reference name, US price, {locale: (display name, description)}
TIPS = [
    ("com.mju5bgnrys.hovir.tip.small", "Tip Small", "0.99", {
        "en-US": ("Small Tip", "Buy the developer a coffee. Unlocks nothing new."),
        "uk": ("Маленький донат", "Пригостіть розробника кавою. Нічого не відкриває."),
        "es-ES": ("Propina pequeña", "Invita un café al desarrollador. No desbloquea nada."),
        "it": ("Mancia piccola", "Offri un caffè allo sviluppatore. Non sblocca nulla."),
        "pt-BR": ("Gorjeta pequena", "Pague um café ao desenvolvedor. Não desbloqueia nada."),
        "pt-PT": ("Gorjeta pequena", "Ofereça um café ao programador. Não desbloqueia nada."),
        "fr-FR": ("Petit pourboire", "Offrez un café au développeur. Ne débloque rien."),
        "de-DE": ("Kleines Trinkgeld", "Ein Kaffee für den Entwickler. Schaltet nichts frei."),
    }),
    ("com.mju5bgnrys.hovir.tip.medium", "Tip Medium", "4.99", {
        "en-US": ("Medium Tip", "A generous thank-you that keeps Hovir growing."),
        "uk": ("Середній донат", "Щира подяка, що допомагає Hovir розвиватися."),
        "es-ES": ("Propina mediana", "Un generoso agradecimiento que hace crecer Hovir."),
        "it": ("Mancia media", "Un grazie generoso che fa crescere Hovir."),
        "pt-BR": ("Gorjeta média", "Um agradecimento generoso que faz o Hovir crescer."),
        "pt-PT": ("Gorjeta média", "Um agradecimento generoso que faz o Hovir crescer."),
        "fr-FR": ("Pourboire moyen", "Un merci généreux qui fait grandir Hovir."),
        "de-DE": ("Mittleres Trinkgeld", "Ein großzügiges Dankeschön, das Hovir wachsen lässt."),
    }),
    ("com.mju5bgnrys.hovir.tip.large", "Tip Large", "49.99", {
        "en-US": ("Big Tip", "Huge support for free, private, offline Hovir."),
        "uk": ("Великий донат", "Велика підтримка вільного й приватного Hovir."),
        "es-ES": ("Propina grande", "Gran apoyo a Hovir: gratis, privado y sin conexión."),
        "it": ("Mancia grande", "Grande sostegno a Hovir: gratis, privato, offline."),
        "pt-BR": ("Gorjeta grande", "Grande apoio ao Hovir: grátis, privado e offline."),
        "pt-PT": ("Gorjeta grande", "Grande apoio ao Hovir: grátis, privado e offline."),
        "fr-FR": ("Gros pourboire", "Un grand soutien à Hovir : gratuit, privé, hors ligne."),
        "de-DE": ("Großes Trinkgeld", "Große Hilfe für Hovir: kostenlos, privat, offline."),
    }),
]


def b64(b: bytes) -> str:
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


def token() -> str:
    """ES256 JWT, signed by openssl (its DER signature turned into the raw r||s JWS wants)."""
    header = b64(json.dumps({"alg": "ES256", "kid": KEY_ID, "typ": "JWT"}).encode())
    now = int(time.time())
    claims = b64(json.dumps({"iss": ISSUER, "iat": now, "exp": now + 1000, "aud": "appstoreconnect-v1"}).encode())
    signing = f"{header}.{claims}".encode()
    der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", KEY], input=signing, capture_output=True, check=True).stdout
    # DER: 30 len 02 rlen r 02 slen s
    i = 2
    assert der[i] == 2; rl = der[i + 1]; r = der[i + 2:i + 2 + rl]; i += 2 + rl
    assert der[i] == 2; sl = der[i + 1]; s = der[i + 2:i + 2 + sl]
    raw = r.lstrip(b"\0").rjust(32, b"\0") + s.lstrip(b"\0").rjust(32, b"\0")
    return f"{header}.{claims}.{b64(raw)}"


def call(method: str, path: str, body=None, raw: bytes = None, url: str = None, headers=None):
    """One request through curl (Xcode's Python timed out on Apple's TLS handshake)."""
    args = ["curl", "-sS", "-g", "--max-time", "120", "-X", method, "-w", "\n%{http_code}", url or API + path]
    if url is None:
        args += ["-H", f"Authorization: Bearer {token()}", "-H", "Content-Type: application/json"]
    for k, v in (headers or {}).items():
        args += ["-H", f"{k}: {v}"]
    data = raw if raw is not None else (json.dumps(body).encode() if body is not None else None)
    if data is not None:
        args += ["--data-binary", "@-"]
    out = subprocess.run(args, input=data, capture_output=True)
    if out.returncode != 0:
        sys.exit(f"{method} {path or url}: curl failed: {out.stderr.decode(errors='replace')}")
    text, _, code = out.stdout.decode(errors="replace").rpartition("\n")
    if not code.startswith("2"):
        sys.exit(f"{method} {path or url}: HTTP {code}\n{text}")
    return json.loads(text) if text.strip() else {}


def write(method: str, path: str, body, what: str):
    print(("  + " if APPLY else "  would ") + what)
    return call(method, path, body) if APPLY else None


def main():
    if not os.path.exists(KEY):
        sys.exit(f"no API key at {KEY}")
    print("Dry run (nothing changes; --apply to do it)\n" if not APPLY else "Applying\n")
    apps = call("GET", f"/v1/apps?filter[bundleId]={BUNDLE_ID}")["data"]
    if not apps:
        sys.exit(f"no app with bundle ID {BUNDLE_ID} in this account")
    app = apps[0]["id"]
    print(f"App: {apps[0]['attributes']['name']} ({app})")
    existing = {p["attributes"]["productId"]: p for p in
                call("GET", f"/v1/apps/{app}/inAppPurchasesV2?limit=200").get("data", [])}
    territories = [t["id"] for t in call("GET", "/v1/territories?limit=200")["data"]]
    print(f"{len(territories)} territories; existing in-app purchases: {sorted(existing) or 'none'}\n")

    for pid, ref, price, locs in TIPS:
        print(f"{pid}  ${price}")
        iap = existing.get(pid)
        if iap:
            iap_id = iap["id"]
            print(f"  exists ({iap['attributes'].get('state')})")
            if not iap["attributes"].get("reviewNote"):
                write("PATCH", f"/v2/inAppPurchases/{iap_id}", {"data": {"type": "inAppPurchases", "id": iap_id,
                      "attributes": {"reviewNote": REVIEW_NOTE}}}, "review note")
        else:
            r = write("POST", "/v2/inAppPurchases", {"data": {"type": "inAppPurchases", "attributes": {
                "name": ref, "productId": pid, "inAppPurchaseType": "CONSUMABLE", "reviewNote": REVIEW_NOTE},
                "relationships": {"app": {"data": {"type": "apps", "id": app}}}}}, f"create consumable '{ref}'")
            iap_id = r["data"]["id"] if r else None

        have = {}
        if iap_id:
            have = {l["attributes"]["locale"]: l for l in
                    call("GET", f"/v2/inAppPurchases/{iap_id}/inAppPurchaseLocalizations?limit=50").get("data", [])}
        for loc, (name, desc) in locs.items():
            assert len(name) <= 30 and len(desc) <= 55, (loc, name, desc)
            if loc in have:
                continue
            write("POST", "/v1/inAppPurchaseLocalizations", {"data": {"type": "inAppPurchaseLocalizations",
                  "attributes": {"locale": loc, "name": name, "description": desc},
                  "relationships": {"inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iap_id}}}}},
                  f"{loc}: {name} | {desc}")

        # price: the US price point, other countries equalized by Apple
        if ONLY_IMAGES:
            pass
        elif iap_id:
            points = call("GET", f"/v2/inAppPurchases/{iap_id}/pricePoints?filter[territory]=USA&limit=8000")["data"]
            point = next((p for p in points if p["attributes"]["customerPrice"] == price), None)
            if not point:
                sys.exit(f"no US price point ${price}")
            write("POST", "/v1/inAppPurchasePriceSchedules", {
                "data": {"type": "inAppPurchasePriceSchedules", "relationships": {
                    "inAppPurchase": {"data": {"type": "inAppPurchases", "id": iap_id}},
                    "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
                    "manualPrices": {"data": [{"type": "inAppPurchasePrices", "id": "${price1}"}]}}},
                "included": [{"type": "inAppPurchasePrices", "id": "${price1}", "attributes": {"startDate": None},
                              "relationships": {"inAppPurchasePricePoint": {"data": {
                                  "type": "inAppPurchasePricePoints", "id": point["id"]}}}}]},
                f"price ${price} in the US, other countries equalized")
            write("POST", "/v1/inAppPurchaseAvailabilities", {"data": {"type": "inAppPurchaseAvailabilities",
                  "attributes": {"availableInNewTerritories": True},
                  "relationships": {"inAppPurchase": {"data": {"type": "inAppPurchases", "id": iap_id}},
                                    "availableTerritories": {"data": [{"type": "territories", "id": t} for t in territories]}}}},
                  f"available in all {len(territories)} territories and new ones")
        else:
            print(f"  would set price ${price} (US) and availability in all {len(territories)} territories")

        # review screenshot
        data = open(SCREENSHOT, "rb").read()
        shot_there = ONLY_IMAGES or bool(iap_id) and bool(
            call("GET", f"/v2/inAppPurchases/{iap_id}/appStoreReviewScreenshot").get("data"))
        if ONLY_IMAGES:
            pass
        elif shot_there:
            print("  review screenshot already there")
        elif not APPLY:
            print(f"  would upload review screenshot {os.path.basename(SCREENSHOT)} ({len(data)} bytes)")
        elif iap_id:
            r = call("POST", "/v1/inAppPurchaseAppStoreReviewScreenshots", {"data": {
                "type": "inAppPurchaseAppStoreReviewScreenshots",
                "attributes": {"fileName": os.path.basename(SCREENSHOT), "fileSize": len(data)},
                "relationships": {"inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iap_id}}}}})
            shot = r["data"]
            for op in shot["attributes"]["uploadOperations"]:
                part = data[op["offset"]:op["offset"] + op["length"]]
                call(op["method"], "", raw=part, url=op["url"],
                     headers={h["name"]: h["value"] for h in op.get("requestHeaders", [])})
            call("PATCH", f"/v1/inAppPurchaseAppStoreReviewScreenshots/{shot['id']}", {"data": {
                "type": "inAppPurchaseAppStoreReviewScreenshots", "id": shot["id"],
                "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
            print("  + review screenshot uploaded")

        # the tip's image (1024 × 1024): the store's replaced when ours differs
        image = os.path.join(os.path.dirname(os.path.abspath(__file__)), f"tip-{pid.rsplit('.', 1)[1]}.jpg")
        data = open(image, "rb").read()
        md5 = hashlib.md5(data).hexdigest()
        old = call("GET", f"/v2/inAppPurchases/{iap_id}/images").get("data", []) if iap_id else []
        if any(o["attributes"].get("sourceFileChecksum") == md5 for o in old):
            print("  image up to date")
        elif not APPLY:
            print(f"  would {'replace the image with' if old else 'upload image'} {os.path.basename(image)}")
        elif iap_id:
            for o in old:
                call("DELETE", f"/v1/inAppPurchaseImages/{o['id']}")
            img = call("POST", "/v1/inAppPurchaseImages", {"data": {"type": "inAppPurchaseImages",
                "attributes": {"fileName": os.path.basename(image), "fileSize": len(data)},
                "relationships": {"inAppPurchase": {"data": {"type": "inAppPurchases", "id": iap_id}}}}})["data"]
            for op in img["attributes"]["uploadOperations"]:
                call(op["method"], "", raw=data[op["offset"]:op["offset"] + op["length"]], url=op["url"],
                     headers={h["name"]: h["value"] for h in op.get("requestHeaders", [])})
            call("PATCH", f"/v1/inAppPurchaseImages/{img['id']}", {"data": {"type": "inAppPurchaseImages",
                 "id": img["id"], "attributes": {"uploaded": True, "sourceFileChecksum": md5}}})
            print(f"  + image {os.path.basename(image)} uploaded" + (" (the old one replaced)" if old else ""))
        print()

    print("Left to do by hand: the Paid Apps agreement (Business: bank, tax) and, on the next version's page, "
          "adding the three tips to the submission.")


if __name__ == "__main__":
    main()
