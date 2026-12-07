#!/usr/bin/env python3
"""The App Store screenshots: the hovir logo, a label, a two-line headline (the second line blue), a subtitle, and
the app's screen in a device, like the English and Ukrainian ones made for 1.3. The raw screens come from
capture-shots.sh (make-shots.sh); this lays them out with Chrome (headless) from an HTML template.

  python3 -I Tools/appstore/frame-shots.py es it pt fr de          # iPhone, 1206 × 2622 -> shots/final/<lang>/
  python3 -I Tools/appstore/frame-shots.py --ipad es it            # 13" iPad, 2064 × 2752 -> shots/final/ipad-13/<lang>/
  python3 -I Tools/appstore/frame-shots.py --duo es it             # iPhone Duo (its inner screen's size, 2007 × 2853;
                                                                   # the screen as captured) -> shots/final/duo/<lang>/
  (no languages: all of them: en uk es it pt fr de; JOBS=6 Chrome processes at once)
On the iPad, "iPhone" in the texts reads "iPad"; a screen not captured there (the keyboard) is left out.
"""
import html, os, struct, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

# per language: screen -> (label, headline line 1, headline line 2 (blue), subtitle)
TEXT = {
    "en": {
        "01-privacy": ("Private by design", "Your voice never", "leaves your iPhone.", "Dictation, translation and voices\nrun entirely on device."),
        "02-listen": ("Listen", "Any page,", "read aloud.", "Share a page or text from any app.\nHovir reads it to you."),
        "05-translation": ("Translation", "Talk across", "languages.", "Ukrainian ⇄ English, phrase by phrase.\nTranslated on device."),
        "06-keyboard": ("Keyboard", "Write", "anywhere.", "Speak or type in any app with the Hovir keyboard.\nYour words stay on your iPhone."),
        "07-history": ("History", "Everything", "in one place.", "Dictations, translations and articles.\nOnly on this iPhone."),
        "badges": ["No cloud", "No data sharing", "No account"],
    },
    "uk": {
        "01-privacy": ("Приватно за задумом", "Ваш голос не залишає", "ваш iPhone.", "Диктування, переклад і голоси\nпрацюють лише на пристрої."),
        "02-listen": ("Слухати", "Будь-яка сторінка", "вголос.", "Поширте сторінку чи текст із будь-якого застосунку.\nHovir прочитає їх вам."),
        "05-translation": ("Переклад", "Говоріть", "різними мовами.", "Українська ⇄ English, фраза за фразою.\nПереклад на пристрої."),
        "06-keyboard": ("Клавіатура", "Пишіть", "будь-де.", "Говоріть чи друкуйте з клавіатурою Hovir.\nВаші слова лишаються на iPhone."),
        "07-history": ("Історія", "Усе", "в одному місці.", "Диктування, переклади й статті.\nЛише на цьому iPhone."),
        "badges": ["Без хмари", "Без передачі даних", "Без акаунта"],
    },
    "es": {
        "01-privacy": ("Privado por diseño", "Tu voz nunca", "sale de tu iPhone.", "Dictado, traducción y voces\nfuncionan solo en el dispositivo."),
        "02-listen": ("Escuchar", "Cualquier página,", "en voz alta.", "Comparte una página o un texto desde cualquier app.\nHovir te lo lee."),
        "05-translation": ("Traducción", "Habla entre", "idiomas.", "Español ⇄ English, frase a frase.\nTraducido en el dispositivo."),
        "06-keyboard": ("Teclado", "Escribe", "en cualquier sitio.", "Habla o escribe en cualquier app con el teclado Hovir.\nTus palabras se quedan en tu iPhone."),
        "07-history": ("Historial", "Todo", "en un solo lugar.", "Dictados, traducciones y artículos.\nSolo en este iPhone."),
        "badges": ["Sin nube", "Sin compartir datos", "Sin cuenta"],
    },
    "it": {
        "01-privacy": ("Privato per scelta", "La tua voce non lascia", "mai il tuo iPhone.", "Dettatura, traduzione e voci\nfunzionano solo sul dispositivo."),
        "02-listen": ("Ascolta", "Ogni pagina,", "letta ad alta voce.", "Condividi una pagina o un testo da qualsiasi app.\nHovir te lo legge."),
        "05-translation": ("Traduzione", "Parla in", "ogni lingua.", "Italiano ⇄ English, frase per frase.\nTradotto sul dispositivo."),
        "06-keyboard": ("Tastiera", "Scrivi", "ovunque.", "Parla o scrivi in ogni app con la tastiera Hovir.\nLe tue parole restano sul tuo iPhone."),
        "07-history": ("Cronologia", "Tutto", "in un unico posto.", "Dettature, traduzioni e articoli.\nSolo su questo iPhone."),
        "badges": ["Niente cloud", "Nessuna condivisione", "Nessun account"],
    },
    "pt": {
        "01-privacy": ("Privado por princípio", "Sua voz nunca", "sai do seu iPhone.", "Ditado, tradução e vozes\nfuncionam só no aparelho."),
        "02-listen": ("Ouvir", "Qualquer página,", "lida em voz alta.", "Compartilhe uma página ou texto de qualquer app.\nO Hovir lê para você."),
        "05-translation": ("Tradução", "Converse em", "qualquer idioma.", "Português ⇄ English, frase a frase.\nTraduzido no aparelho."),
        "06-keyboard": ("Teclado", "Escreva", "em qualquer lugar.", "Fale ou digite em qualquer app com o teclado Hovir.\nSuas palavras ficam no seu iPhone."),
        "07-history": ("Histórico", "Tudo", "em um só lugar.", "Ditados, traduções e artigos.\nSó neste iPhone."),
        "badges": ["Sem nuvem", "Sem compartilhar dados", "Sem conta"],
    },
    "fr": {
        "01-privacy": ("Privé par conception", "Votre voix ne quitte", "jamais votre iPhone.", "Dictée, traduction et voix\nfonctionnent sur l'appareil."),
        "02-listen": ("Écouter", "Toute page,", "lue à voix haute.", "Partagez une page ou un texte depuis n'importe quelle app.\nHovir vous le lit."),
        "05-translation": ("Traduction", "Parlez toutes", "les langues.", "Français ⇄ English, phrase par phrase.\nTraduit sur l'appareil."),
        "06-keyboard": ("Clavier", "Écrivez", "partout.", "Parlez ou tapez dans toutes les apps avec le clavier Hovir.\nVos mots restent sur votre iPhone."),
        "07-history": ("Historique", "Tout", "au même endroit.", "Dictées, traductions et articles.\nUniquement sur cet iPhone."),
        "badges": ["Pas de cloud", "Aucun partage", "Pas de compte"],
    },
    "de": {
        "01-privacy": ("Privat aus Prinzip", "Deine Stimme verlässt", "nie dein iPhone.", "Diktat, Übersetzung und Stimmen\nlaufen nur auf dem Gerät."),
        "02-listen": ("Zuhören", "Jede Seite,", "vorgelesen.", "Teile eine Seite oder einen Text aus jeder App.\nHovir liest ihn dir vor."),
        "05-translation": ("Übersetzung", "Sprich über", "Sprachen hinweg.", "Deutsch ⇄ English, Satz für Satz.\nAuf dem Gerät übersetzt."),
        "06-keyboard": ("Tastatur", "Schreib", "überall.", "Sprich oder tippe in jeder App mit der Hovir-Tastatur.\nDeine Worte bleiben auf deinem iPhone."),
        "07-history": ("Verlauf", "Alles", "an einem Ort.", "Diktate, Übersetzungen und Artikel.\nNur auf diesem iPhone."),
        "badges": ["Keine Cloud", "Keine Datenweitergabe", "Kein Konto"],
    },
}

SCREENS = ["01-privacy", "02-listen", "05-translation", "06-keyboard", "07-history"]

# the logo: the icon's four bars and "hovir" (as the app's wordmark)
LOGO = """<svg width="78" height="78" viewBox="0 0 1024 1024"><g fill="#0b0b0d">
<rect x="229.7" y="372.5" width="99.2" height="279.0" rx="49.6"/><rect x="397.1" y="233.0" width="99.2" height="558.0" rx="49.6"/>
<rect x="564.5" y="319.8" width="99.2" height="384.4" rx="49.6"/><rect x="731.9" y="412.8" width="99.2" height="198.4" rx="49.6"/></g></svg>"""

# the two canvases: the store's sizes (iPhone 6.1" set: 1206 × 2622; iPad 13" set: 2064 × 2752), a scale for the
# texts, and the device the screen sits in (width, corner, bezel; the iPhone's side buttons)
DEVICES = {
    "iphone": dict(w=1206, h=2622, k=1.0, dev=800, dev_privacy=720, radius=128, bezel=22, buttons=True, raw="", out=""),
    "ipad": dict(w=2064, h=2752, k=1.45, dev=1640, dev_privacy=1520, radius=96, bezel=34, buttons=False,
                 raw="ipad-13", out="ipad-13"),
    "duo": dict(w=2007, h=2853, k=1.5, dev=1180, dev_privacy=1080, radius=150, bezel=30, buttons=False,
                raw="duo", out="duo"),
}


def png_size(path):
    """A PNG's width and height, from its header."""
    with open(path, "rb") as f:
        head = f.read(24)
    return struct.unpack(">II", head[16:24])

PAGE = """<!doctype html><html><head><meta charset="utf-8"><style>
@font-face {{ font-family: "HovirRounded"; src: url("file:///System/Library/Fonts/SFNSRounded.ttf"); font-weight: 100 900; }}
* {{ margin: 0; padding: 0; box-sizing: border-box; }}
html, body {{ width: {w}px; height: {h}px; overflow: hidden; }}
body {{ font-family: -apple-system, "SF Pro Display", "Helvetica Neue", sans-serif; text-align: center; color: #0b0b0d;
  background: linear-gradient(180deg, #f7f9fd 0%, #f2f5fb 38%, #dfe8f8 72%, #b9cdf2 100%); position: relative; }}
.logo {{ position: absolute; top: {logotop}px; left: 0; right: 0; display: flex; justify-content: center; align-items: center; gap: 2px; }}
.logo svg {{ width: {logosize}px; height: {logosize}px; }}
.logo span {{ font-family: "HovirRounded", -apple-system; font-weight: 800; font-size: {logofont}px; letter-spacing: -1px; }}
.label {{ position: absolute; top: {labeltop}px; left: 0; right: 0; color: #0057B7; font-weight: 700; font-size: {labelfont}px; letter-spacing: 0.22em; text-transform: uppercase; }}
.head {{ position: absolute; top: {headtop}px; left: 40px; right: 40px; font-weight: 800; font-size: {size}px; line-height: 1.05; letter-spacing: -0.035em; }}
.head .blue {{ color: #0057B7; display: block; }}
.sub {{ position: absolute; top: {subtop}px; left: 60px; right: 60px; color: #4a4f5a; font-size: {subfont}px; line-height: 1.32; white-space: pre-line; }}
.badges {{ position: absolute; top: {badgetop}px; left: 0; right: 0; display: flex; justify-content: center; gap: {badgegap}px; }}
.badges span {{ background: #fff; border-radius: 40px; padding: {badgepadv}px {badgepadh}px; font-size: {badgefont}px; font-weight: 600; color: #2a2e36;
  box-shadow: 0 2px 10px rgba(20,40,90,.08); }}
.badges span:before {{ content: "✓ "; color: #0057B7; font-weight: 800; }}
.phone {{ position: absolute; left: 50%; transform: translateX(-50%); top: {phonetop}px; width: {phonew}px; height: {phoneh}px;
  border-radius: {radius}px; padding: {bezel}px; background: linear-gradient(145deg, #5b5d63 0%, #2b2c30 30%, #121214 60%, #3e4045 100%);
  box-shadow: 0 40px 90px rgba(30,60,140,.28), inset 0 0 0 3px #6e7076; }}
.phone img {{ width: 100%; height: 100%; border-radius: {inner}px; display: block; object-fit: cover; object-position: top; }}
.btn {{ position: absolute; width: 8px; background: #3a3b3f; border-radius: 4px; }}
</style></head><body>
<div class="logo">{logo}<span>hovir</span></div>
<div class="label">{label}</div>
<div class="head">{h1}<span class="blue">{h2}</span></div>
<div class="sub">{sub}</div>
{badges}
<div class="phone"><img src="{img}">{buttons}</div>
</body></html>"""

BUTTONS = """
  <div class="btn" style="left:-9px;top:250px;height:90px"></div>
  <div class="btn" style="left:-9px;top:390px;height:160px"></div>
  <div class="btn" style="left:-9px;top:580px;height:160px"></div>
  <div class="btn" style="right:-9px;top:440px;height:230px"></div>"""


def render(lang, screen, device="iphone"):
    d = DEVICES[device]
    k = d["k"]
    label, h1, h2, sub = TEXT[lang][screen]
    badge_texts = TEXT[lang]["badges"]
    if device == "ipad":
        label, h1, h2, sub = (t.replace("iPhone", "iPad") for t in (label, h1, h2, sub))
    raw = os.path.join(HERE, "shots", "raw", d["raw"], lang, screen + ".png")
    if not os.path.exists(raw):
        if screen != "06-keyboard" or device == "iphone":
            print(f"missing {raw} (capture-shots.sh {lang})", file=sys.stderr)
        return
    out_dir = os.path.join(HERE, "shots", "final", d["out"], lang)
    os.makedirs(out_dir, exist_ok=True)
    out = os.path.join(out_dir, screen + ".png")
    privacy = screen == "01-privacy"
    longest = max(len(h1), len(h2))
    size = int((108 if longest <= 18 else 96 if longest <= 22 else 86) * k)
    headtop = int(290 * k)
    subtop = headtop + int(size * 1.05 * 2) + int(34 * k)
    line = int(53 * k)
    badgetop = subtop + 2 * line + int(40 * k)
    phonetop = badgetop + int(110 * k) if privacy else subtop + 2 * line + int(90 * k)
    phonew = d["dev_privacy"] if privacy else d["dev"]
    bezel = d["bezel"]
    # the screen's own proportions (as captured: the Duo's outer screen isn't the canvas's shape) plus the bezel;
    # the bottom runs off the image
    rw, rh = png_size(raw)
    phoneh = int((phonew - 2 * bezel) * rh / rw) + 2 * bezel
    badges = ('<div class="badges">' + "".join(f"<span>{html.escape(b)}</span>" for b in badge_texts) + "</div>") if privacy else ""
    page = PAGE.format(w=d["w"], h=d["h"], size=size, headtop=headtop, subtop=subtop, badgetop=badgetop,
                       phonetop=phonetop, phonew=phonew, phoneh=phoneh, radius=d["radius"], bezel=bezel,
                       inner=d["radius"] - bezel, logotop=int(128 * k), logosize=int(78 * k), logofont=int(72 * k),
                       labeltop=int(228 * k), labelfont=int(30 * k), subfont=int(40 * k), badgegap=int(14 * k),
                       badgepadv=int(14 * k), badgepadh=int(24 * k), badgefont=int(28 * k),
                       buttons=BUTTONS if d["buttons"] else "",
                       logo=LOGO, label=html.escape(label), h1=html.escape(h1), h2=html.escape(h2), sub=html.escape(sub),
                       badges=badges, img="file://" + raw)
    with tempfile.NamedTemporaryFile("w", suffix=".html", delete=False, encoding="utf-8") as f:
        f.write(page)
        path = f.name
    subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=1",
                    "--allow-file-access-from-files", f"--screenshot={out}", f"--window-size={d['w']},{d['h']}",
                    "file://" + path], check=True, capture_output=True)
    os.unlink(path)
    print(out)


if __name__ == "__main__":
    # every (language, screen) at once, a few Chrome processes at a time
    from concurrent.futures import ThreadPoolExecutor
    device = "ipad" if "--ipad" in sys.argv else "duo" if "--duo" in sys.argv else "iphone"
    langs = [a for a in sys.argv[1:] if not a.startswith("--")] or list(TEXT.keys())
    jobs = [(lang, screen, device) for lang in langs for screen in SCREENS]
    with ThreadPoolExecutor(max_workers=int(os.environ.get("JOBS", "6"))) as pool:
        list(pool.map(lambda j: render(*j), jobs))
