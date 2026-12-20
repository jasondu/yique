"""Render five self-contained locale pages for GitHub Pages using only Python 3."""
import hashlib
import html
import json
from pathlib import Path
import re
import shutil

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "website"
DEST = ROOT / ".build/site"
URL = "https://yique.wxa.net.cn/"
LANGS = {"en": "English", "zh-CN": "简体中文", "zh-TW": "繁體中文", "ja": "日本語", "ko": "한국어"}
TOKEN = re.compile(r"{{(\w+)}}")


def digest(name):
    return hashlib.sha256((SRC / name).read_bytes()).hexdigest()[:8]


def render(template, language, root=False):
    data = json.loads((SRC / "locales" / (language + ".json")).read_text(encoding="utf-8"))
    prefix = "./" if root else "../"
    fields = {
        "lang": language,
        "prefix": prefix,
        "canonical": URL + language + "/",
        "cssVersion": digest("style.css"),
        "jsVersion": digest("site.js"),
        "alternates": "\n  ".join(
            f'<link rel="alternate" hreflang="{code}" href="{URL}{code}/">' for code in LANGS
        ) + f'\n  <link rel="alternate" hreflang="x-default" href="{URL}">',
        "redirect": '<script src="./detect.js?v=' + digest("detect.js") + '"></script>' if root else "",
        "options": "".join(
            f'<option value="{prefix}{code}/" lang="{code}"{" selected" if language == code else ""}>{name}</option>'
            for code, name in LANGS.items()
        ),
    }
    expected = set(TOKEN.findall(template)) - fields.keys()
    if expected != data.keys():
        raise ValueError(f"{language}: missing or unused keys {expected ^ data.keys()}")
    fields.update({k: html.escape(v) for k, v in data.items()})
    page = TOKEN.sub(lambda m: fields[m[1]], template)
    output = DEST if root else DEST / language
    output.mkdir(parents=True, exist_ok=True)
    (output / "index.html").write_text(page, encoding="utf-8")


if __name__ == "__main__":
    template = (SRC / "index.html").read_text(encoding="utf-8")
    render(template, "en", root=True)
    for code in LANGS:
        render(template, code)
    shutil.copytree(SRC / "assets", DEST / "assets", dirs_exist_ok=True)
    for name in ["site.js", "style.css", "detect.js"]:
        shutil.copyfile(SRC / name, DEST / name)
