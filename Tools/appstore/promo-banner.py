#!/usr/bin/env python3
"""The repository's promo banner (README top, GitHub social preview): the hovir logo, the store's tagline and three
of the app's screens in iPhone frames, in the App Store screenshots' style. From the raw English screens
(capture-shots.sh en); Chrome headless renders the HTML.

  python3 -I Tools/appstore/promo-banner.py     # -> docs/promo.png (2560 × 1280), docs/social-preview.png (1280 × 640)
"""
import os, subprocess, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
RAW = os.path.join(HERE, "shots", "raw", "en")
LOGO = open(os.path.join(HERE, "frame-shots.py"), encoding="utf-8").read().split('LOGO = """')[1].split('"""')[0]

PAGE = """<!doctype html><html><head><meta charset="utf-8"><style>
@font-face {{ font-family: "HovirRounded"; src: url("file:///System/Library/Fonts/SFNSRounded.ttf"); font-weight: 100 900; }}
* {{ margin: 0; padding: 0; box-sizing: border-box; }}
html, body {{ width: 1280px; height: 640px; overflow: hidden; }}
body {{ font-family: -apple-system, "SF Pro Display", sans-serif; color: #0b0b0d; position: relative;
  background: radial-gradient(120% 140% at 85% 110%, #a9c3f2 0%, #dfe8f8 45%, #f6f8fc 75%); }}
.text {{ position: absolute; left: 72px; top: 0; bottom: 0; width: 540px; display: flex; flex-direction: column; justify-content: center; }}
.logo {{ display: flex; align-items: center; gap: 2px; margin-bottom: 26px; }}
.logo svg {{ width: 58px; height: 58px; }}
.logo span {{ font-family: "HovirRounded", -apple-system; font-weight: 800; font-size: 54px; letter-spacing: -1px; }}
h1 {{ font-size: 58px; line-height: 1.04; font-weight: 800; letter-spacing: -0.035em; }}
h1 b {{ color: #0057B7; display: block; }}
p {{ margin-top: 22px; font-size: 21px; line-height: 1.4; color: #4a4f5a; }}
.tags {{ margin-top: 26px; display: flex; flex-wrap: nowrap; gap: 8px; }}
.tags span {{ background: #fff; border-radius: 30px; padding: 8px 13px; font-size: 15px; font-weight: 600; color: #2a2e36;
  box-shadow: 0 2px 8px rgba(20,40,90,.08); }}
.tags span:before {{ content: "✓ "; color: #0057B7; font-weight: 800; }}
.phone {{ position: absolute; width: 230px; height: 488px; border-radius: 40px; padding: 7px;
  background: linear-gradient(145deg, #5b5d63, #1a1a1d 45%, #3e4045); box-shadow: 0 24px 60px rgba(30,60,140,.30), inset 0 0 0 1.5px #6e7076; }}
.phone img {{ width: 100%; height: 100%; border-radius: 33px; object-fit: cover; object-position: top; display: block; }}
</style></head><body>
<div class="text">
  <div class="logo">{logo}<span>hovir</span></div>
  <h1>Private AI dictation<b>keyboard for iPhone.</b></h1>
  <p>Speak in any app. Speech to text, live translation and reading aloud, all on your iPhone. Open source.</p>
  <div class="tags"><span>Works offline</span><span>No cloud</span><span>No account</span><span>7 languages</span></div>
</div>
<div class="phone" style="left: 655px; top: 92px; transform: rotate(-4deg);"><img src="file://{raw}/01-privacy.png"></div>
<div class="phone" style="left: 1010px; top: 92px; transform: rotate(4deg);"><img src="file://{raw}/05-translation.png"></div>
<div class="phone" style="left: 830px; top: 56px; z-index: 2;"><img src="file://{raw}/06-keyboard.png"></div>
</body></html>"""


def render(out, scale):
    page = PAGE.format(logo=LOGO, raw=RAW)
    with tempfile.NamedTemporaryFile("w", suffix=".html", delete=False, encoding="utf-8") as f:
        f.write(page)
        path = f.name
    subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", f"--force-device-scale-factor={scale}",
                    "--allow-file-access-from-files", f"--screenshot={out}", "--window-size=1280,640", "file://" + path],
                   check=True, capture_output=True)
    os.unlink(path)
    print(out)


if __name__ == "__main__":
    docs = os.path.join(ROOT, "docs")
    os.makedirs(docs, exist_ok=True)
    render(os.path.join(docs, "promo.png"), 2)
    render(os.path.join(docs, "social-preview.png"), 1)
