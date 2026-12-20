"""Verify the deployed documents, links and language metadata without a browser."""
import json
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
SITE = ROOT / ".build/site"
CODES = {"en", "zh-CN", "zh-TW", "ja", "ko"}


class Document(HTMLParser):
    def __init__(self):
        super().__init__()
        self.tags = []

    def handle_starttag(self, tag, attrs):
        self.tags.append((tag, dict(attrs)))

    def find(self, name):
        return [attrs for tag, attrs in self.tags if tag == name]


for path in ["", *sorted(CODES)]:
    lang = path or "en"
    page = (SITE / path / "index.html").read_text(encoding="utf-8")
    data = json.loads((ROOT / "website/locales" / (lang + ".json")).read_text(encoding="utf-8"))
    doc = Document()
    doc.feed(page)
    assert "{{" not in page and doc.find("html")[0]["lang"] == lang
    assert all(value.strip() for key, value in data.items() if key not in {"latin", "period"})
    assert data["availability"].find("v0.2.0") >= 0 and "v0.1.0" in data["version"]
    assert ("detect.js?" in page) == (not path)
    assert {x["hreflang"] for x in doc.find("link") if "hreflang" in x} == CODES | {"x-default"}
    assert [x["lang"] for x in doc.find("option") if "selected" in x] == [lang]
    assert {x["lang"] for x in doc.find("option")} == CODES
    ids = [x["id"] for _, x in doc.tags if "id" in x]
    assert len(set(ids)) == len(ids)
    for tag, attrs in doc.tags:
        for name in ["aria-controls", "aria-labelledby", "data-dialog", "data-copy"]:
            if name in attrs:
                assert attrs[name] in ids, attrs
        for key in ["src", "href", "value"] if tag == "option" else ["src", "href"]:
            link = urlsplit(attrs.get(key, ""))
            if link.netloc:
                assert link.scheme == "https"
            elif link.path:
                target = (SITE / path / link.path).resolve()
                assert target.exists() and SITE in target.parents, link
            elif link.fragment:
                assert link.fragment in ids
    assert "releases/download/v0.1.0/yique-0.1.0.tar.gz" in page
    assert "brew install --build-from-source jasondu/yique/yique" in page
    assert "releases/download/v0.2.0" not in page
    assert page.count("E504") == 2
    print("PASS", path or "root", "metadata, switcher, links, demos and stable installation")
