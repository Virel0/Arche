"""Turn the books and manga in this folder into what the prototype reads.

It stands in for Melete, which doesn't serve books yet: it writes the same shapes the
design in Melete's docs/BOOKS.md proposes, so the prototype reads data the way the app will.

- Manga (CBZ): a Divina-shaped manifest per volume (reading order of images with their
  sizes, right to left, double pages marked, chapters from the file names), the cover, and
  for the volumes named in FULL_VOLUMES every page resized for a screen.
- Ebooks (EPUB): a WebPub-shaped manifest (title, author, chapters with word counts) and
  each chapter's text as blocks, cleaned to headings, paragraphs and images; the cover and
  the book's own illustrations.

Files are read in place and never changed. Output goes to design/media/, which is derived
from books you own: keep it out of any public repository.

Run from anywhere:  python3 -I design/tools/prepare.py
Needs macOS (sips, to resize images). Standard library only.
"""

import html.parser
import json
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "design" / "media"
FULL_VOLUMES = {4, 5}          # volumes whose every page is prepared
PAGE_HEIGHT = 1800             # a page "at the device's size": a large phone or an iPad
COVER_WIDTH = 600
IMAGE_EXT = (".jpg", ".jpeg", ".png", ".webp")


def sips(src: Path, dst: Path, *, height=None, width=None):
    args = ["sips", "-s", "format", "jpeg", "-s", "formatOptions", "82"]
    if height:
        args += ["--resampleHeight", str(height)]
    if width:
        args += ["--resampleWidth", str(width)]
    subprocess.run(args + [str(src), "--out", str(dst)], check=True, capture_output=True)


def size_of(path: Path):
    out = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", str(path)],
                         check=True, capture_output=True, text=True).stdout
    w = int(re.search(r"pixelWidth: (\d+)", out).group(1))
    h = int(re.search(r"pixelHeight: (\d+)", out).group(1))
    return w, h


# ---------- manga ----------

CBZ_NAME = re.compile(r"^(?P<series>.+?) v(?P<vol>\d+) \((?P<year>\d{4})\)")
PAGE_NAME = re.compile(r"c(?P<chapter>\d+(?:\.\d+)?) \(v\d+\) - p(?P<first>\d+)(?:-p(?P<last>\d+))?")


def prepare_cbz(path: Path):
    m = CBZ_NAME.match(path.name)
    if not m:
        return None
    series, vol, year = m["series"], int(m["vol"]), int(m["year"])
    slug = f"{re.sub(r'[^a-z0-9]+', '-', series.lower()).strip('-')}-v{vol:02d}"
    dest = OUT / "manga" / slug
    dest.mkdir(parents=True, exist_ok=True)
    full = vol in FULL_VOLUMES

    with zipfile.ZipFile(path) as z, tempfile.TemporaryDirectory() as tmp:
        names = sorted(n for n in z.namelist() if n.lower().endswith(IMAGE_EXT))
        pages, chapters = [], []
        for i, name in enumerate(names):
            pm = PAGE_NAME.search(name)
            chapter = pm["chapter"].lstrip("0") if pm else "?"
            double = bool(pm and pm["last"])
            href = f"p{i:03d}.jpg"
            out = dest / href
            if (full or i == 0) and not out.exists():
                src = Path(tmp) / f"src{Path(name).suffix}"
                src.write_bytes(z.read(name))
                if i == 0:
                    sips(src, dest / "cover.jpg", width=COVER_WIDTH)
                if full:
                    sips(src, out, height=PAGE_HEIGHT)
            if out.exists():
                w, h = size_of(out)
            else:
                w, h = (2 * 1200 if double else 1200), PAGE_HEIGHT  # not prepared: shape only
            double = double or w > h
            pages.append({"href": href if full else None, "type": "image/jpeg",
                          "width": w, "height": h,
                          "properties": {"page": "center" if double else None, "double": double}})
            if not chapters or chapters[-1]["number"] != chapter:
                chapters.append({"number": chapter, "title": f"Chapter {chapter}", "start": i})

    manifest = {
        "@context": "https://readium.org/webpub-manifest/context.jsonld",
        "metadata": {"@type": "http://schema.org/ComicIssue", "conformsTo": "https://readium.org/webpub-manifest/profiles/divina",
                     "title": f"{series}, Vol. {vol}", "series": series, "position": vol,
                     "published": year, "readingProgression": "rtl", "numberOfPages": len(pages),
                     "prepared": full},
        "links": [{"rel": "cover", "href": "cover.jpg"}],
        "readingOrder": pages,
        "toc": chapters,
    }
    (dest / "manifest.json").write_text(json.dumps(manifest, indent=1))
    return {"kind": "manga", "id": slug, "series": series, "volume": vol, "year": year,
            "pages": len(pages), "prepared": full, "path": f"media/manga/{slug}/"}


# ---------- ebooks ----------

class Blocks(html.parser.HTMLParser):
    """Keeps headings, paragraphs and images; drops everything else (the allowlist idea)."""
    KEEP = {"h1", "h2", "h3", "h4", "p", "blockquote"}

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.blocks, self.tag, self.buf, self.skip = [], None, [], 0
        self.images = []

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag in ("script", "style"):
            self.skip += 1
        elif tag in self.KEEP and self.tag is None:
            self.tag, self.buf = tag, []
        elif tag == "img" or tag == "image":
            src = a.get("src") or a.get("xlink:href") or a.get("href")
            if src:
                self.flush()
                self.blocks.append({"t": "img", "src": src})
                self.images.append(src)
        elif tag == "br" and self.tag:
            self.buf.append(" ")
        elif tag in ("i", "em") and self.tag:
            self.buf.append("\u0001")
        elif tag == "hr":
            self.flush()
            self.blocks.append({"t": "break"})

    def handle_endtag(self, tag):
        if tag in ("script", "style"):
            self.skip -= 1
        elif tag in ("i", "em") and self.tag:
            self.buf.append("\u0002")
        elif tag == self.tag:
            self.flush()

    def handle_data(self, data):
        if self.tag and not self.skip:
            self.buf.append(data)

    def flush(self):
        if self.tag:
            text = re.sub(r"\s+", " ", "".join(self.buf)).strip()
            text = text.replace("\u0001 ", " \u0001").replace(" \u0002", "\u0002 ")
            if text.replace("\u0001", "").replace("\u0002", ""):
                self.blocks.append({"t": "h" if self.tag[0] == "h" else "p", "x": text})
        self.tag, self.buf = None, []


NS = {"opf": "http://www.idpf.org/2007/opf", "dc": "http://purl.org/dc/elements/1.1/",
      "c": "urn:oasis:names:tc:opendocument:xmlns:container"}


def read_ncx(z, opf_path, manifest, resolve):
    """The EPUB 2 table of contents as {file in the zip: chapter title}; empty without one."""
    ncx_ns = "{http://www.daisy.org/z3986/2005/ncx/}"
    item = next((i for i in manifest.values() if i.get("media-type") == "application/x-dtbncx+xml"), None)
    if item is None:
        return {}
    ncx_name = resolve(opf_path, item.get("href"))
    titles = {}
    for point in ET.fromstring(z.read(ncx_name)).iter(f"{ncx_ns}navPoint"):
        label = point.findtext(f".//{ncx_ns}text", "").strip()
        target = resolve(ncx_name, point.find(f"{ncx_ns}content").get("src"))
        if label and target not in titles:
            titles[target] = label.title() if label.isupper() else label
    return titles


def prepare_epub(path: Path):
    with zipfile.ZipFile(path) as z:
        opf_path = ET.fromstring(z.read("META-INF/container.xml")).find(".//c:rootfile", NS).get("full-path")
        base = PurePosixPath(opf_path).parent
        opf = ET.fromstring(z.read(opf_path))
        title = opf.findtext(".//dc:title", "", NS).strip()
        author = opf.findtext(".//dc:creator", "", NS).strip()
        manifest = {i.get("id"): i for i in opf.find("opf:manifest", NS)}
        spine = [manifest[r.get("idref")] for r in opf.find("opf:spine", NS)]
        cover_item = next((i for i in manifest.values()
                           if "cover-image" in (i.get("properties") or "")
                           or (i.get("id") or "").lower() in ("cover", "cover-image", "coverimage")
                           and i.get("media-type", "").startswith("image")), None)

        slug = re.sub(r"[^a-z0-9]+", "-", title.lower()).strip("-")
        dest = OUT / "books" / slug
        (dest / "img").mkdir(parents=True, exist_ok=True)

        def resolve(rel_to, href):
            parts = []
            for p in (PurePosixPath(rel_to).parent / href.split("#")[0]).parts:
                if p == "..":
                    parts.pop()
                elif p != ".":
                    parts.append(p)
            return "/".join(parts)

        def export_image(zip_name):
            out_name = re.sub(r"[^A-Za-z0-9.]+", "_", zip_name)
            out = dest / "img" / (Path(out_name).stem + ".jpg")
            if not out.exists():
                with tempfile.TemporaryDirectory() as tmp:
                    src = Path(tmp) / ("src" + PurePosixPath(zip_name).suffix)
                    src.write_bytes(z.read(zip_name))
                    sips(src, out, width=1400)
            w, h = size_of(out)
            return f"img/{out.name}", w, h

        cover_href = None
        if cover_item is not None:
            zname = resolve(opf_path, cover_item.get("href"))
            with tempfile.TemporaryDirectory() as tmp:
                src = Path(tmp) / ("src" + PurePosixPath(zname).suffix)
                src.write_bytes(z.read(zname))
                sips(src, dest / "cover.jpg", width=COVER_WIDTH)
                cover_href = "cover.jpg"
                sips(src, dest / "cover-large.jpg", width=1400)

        sections = []
        for item in spine:
            href = str(base / item.get("href")) if str(base) != "." else item.get("href")
            p = Blocks()
            p.feed(z.read(href).decode("utf-8", "replace"))
            p.flush()
            blocks = []
            for b in p.blocks:
                if b["t"] == "img":
                    try:
                        src, w, h = export_image(resolve(href, b["src"]))
                    except KeyError:
                        continue
                    blocks.append({"t": "img", "src": src, "w": w, "h": h})
                else:
                    blocks.append(b)
            if not blocks:
                continue
            words = sum(len(b.get("x", "").split()) for b in blocks)
            heading = next((b["x"] for b in blocks if b["t"] == "h"), None)
            sections.append({"blocks": blocks, "words": words, "heading": heading, "href": href})

        toc_titles = read_ncx(z, opf_path, manifest, resolve)

    # Chapters come from the table of contents (NCX), as Melete's design reads them: a spine
    # item the TOC points at starts a chapter, the items after it join it. Without a TOC,
    # a section with a heading starts one.
    chapters = []
    for s in sections:
        toc_title = toc_titles.get(s["href"])
        if toc_title:
            s["heading"] = toc_title
            chapters.append(s)
        elif (toc_titles or s["heading"] is None) and chapters:
            chapters[-1]["blocks"] += s["blocks"]
            chapters[-1]["words"] += s["words"]
        else:
            chapters.append(s)
    toc = []
    for n, c in enumerate(chapters):
        name = f"c{n:03d}.json"
        (dest / name).write_text(json.dumps({"blocks": c["blocks"]}))
        heading = (c["heading"] or "").replace("\u0001", "").replace("\u0002", "")
        toc.append({"href": name, "title": heading[:80] or "Front matter", "words": c["words"],
                    "images": sum(1 for b in c["blocks"] if b["t"] == "img")})

    series = re.search(r"\[(.+?) (\d+)\]", path.name)
    (dest / "manifest.json").write_text(json.dumps({
        "metadata": {"conformsTo": "https://readium.org/webpub-manifest/profiles/epub",
                     "title": title, "author": author, "readingProgression": "ltr",
                     "series": series[1] if series else None,
                     "position": int(series[2]) if series else None,
                     "words": sum(t["words"] for t in toc)},
        "links": [{"rel": "cover", "href": cover_href}] if cover_href else [],
        "toc": toc,
    }, indent=1))
    return {"kind": "book", "id": slug, "title": title, "author": author,
            "series": series[1] if series else None, "position": int(series[2]) if series else None,
            "words": sum(t["words"] for t in toc), "chapters": len(toc),
            "path": f"media/books/{slug}/"}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    library = []
    for cbz in sorted(ROOT.glob("*.cbz")):
        print("manga:", cbz.name, file=sys.stderr)
        entry = prepare_cbz(cbz)
        if entry:
            library.append(entry)
    epub_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT
    for epub in sorted(epub_dir.glob("*.epub")):
        print("book:", epub.name, file=sys.stderr)
        library.append(prepare_epub(epub))
    (OUT / "library.json").write_text(json.dumps(library, indent=1))
    print(f"{len(library)} items -> {OUT}", file=sys.stderr)


if __name__ == "__main__":
    main()
