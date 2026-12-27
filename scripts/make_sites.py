"""Writes the bundled site list and logos. A developer runs this; the app never downloads anything.

    python3 scripts/make_sites.py [totp.json simple-icons.tgz]

Starts from the 2FA Directory (https://2fa.directory, MIT License) and applies `site_corrections.json`, which is where
every change made by hand belongs, so running this again keeps it. Without files it downloads the current directory and the
pinned Simple Icons release, and checks the release against the checksum below.

Logos are taken only when Simple Icons lists no separate license for them, or CC0. It prints the ones it left out.
Afterwards run `cd Core && swift test`, and read the diff: a wrong address offers a code on the wrong site.
"""
import base64, hashlib, io, json, pathlib, re, shutil, sys, tarfile, unicodedata, urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = "https://api.2fa.directory/v3/totp.json"
OUT = ROOT / "Core/Sources/WAuthCore/Resources/sites.json"
LOGOS = ROOT / "Shared/Resources/Brands.xcassets"
ICONS_VERSION = "16.41.0"
ICONS_CHECKSUM = "sha512-29nOUWjDlGmcPn2IOPbYRsvDDPnQgtI3WHv2Fm/BD4eVe8rtdf+h07v4rAEco0B/jx9H3vsFjPbKZzrbzs/xbQ=="
ICONS_SOURCE = f"https://registry.npmjs.org/simple-icons/-/simple-icons-{ICONS_VERSION}.tgz"
INK = "0B1017"  # WD.ink in Shared/Theme.swift
HOST = re.compile(r"(?=.{1,253}$)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9-]*[a-z][a-z0-9-]*")


def fetch(url):
    request = urllib.request.Request(url, headers={"User-Agent": "make-sites"})
    with urllib.request.urlopen(request, timeout=120) as response:
        return response.read()


def directory():
    return json.loads(pathlib.Path(sys.argv[1]).read_bytes() if len(sys.argv) > 1 else fetch(SOURCE))


class Icons:
    """The pinned Simple Icons release, read in memory."""

    def __init__(self):
        data = pathlib.Path(sys.argv[2]).read_bytes() if len(sys.argv) > 2 else fetch(ICONS_SOURCE)
        if "sha512-" + base64.b64encode(hashlib.sha512(data).digest()).decode() != ICONS_CHECKSUM:
            sys.exit("The Simple Icons file doesn't match the pinned checksum.")
        self.archive = tarfile.open(fileobj=io.BytesIO(data))
        listed = json.loads(self.read("data/simple-icons.json"))
        listed = listed["icons"] if isinstance(listed, dict) else listed
        self.by_slug, self.by_name = {}, {}
        for icon in listed:
            icon["slug"] = icon.get("slug") or slug(icon["title"])
            self.by_slug[icon["slug"]] = icon
            for name in [icon["title"], *icon.get("aliases", {}).get("aka", [])]:
                self.by_name.setdefault(key(name), {})[icon["slug"]] = icon

    def read(self, path):
        return self.archive.extractfile("package/" + path).read()

    def find(self, names):
        """The one logo these names point to, or None."""
        found = {s: i for name in names for s, i in self.by_name.get(key(name), {}).items()}
        return next(iter(found.values())) if len(found) == 1 else None

    def svg(self, name):
        text = self.read(f"icons/{name}.svg").decode()
        if not text.startswith("<svg") or "<script" in text or "href" in text:
            sys.exit(f"{name}.svg is not a plain drawing.")
        return text


def slug(title):
    """Simple Icons' own rule for file names."""
    special = {"+": "plus", ".": "dot", "&": "and", "\u0111": "d", "\u0127": "h", "\u0131": "i", "\u0138": "k",
               "\u0140": "l", "\u0142": "l", "\u00df": "ss", "\u0167": "t", "\u00f8": "o"}
    text = unicodedata.normalize("NFD", "".join(special.get(c, c) for c in title.lower()))
    return re.sub(r"[^a-z0-9]", "", text)


def key(name):
    return "".join(c for c in name.lower() if c.isalnum())


def contrast(a, b):
    def light(color):
        parts = [int(color[i:i + 2], 16) / 255 for i in (0, 2, 4)]
        r, g, b = [p / 12.92 if p <= 0.03928 else ((p + 0.055) / 1.055) ** 2.4 for p in parts]
        return 0.2126 * r + 0.7152 * g + 0.0722 * b

    high, low = sorted([light(a), light(b)], reverse=True)
    return (high + 0.05) / (low + 0.05)


def write_logos(icons, used):
    for old in LOGOS.glob("brand-*.imageset"):
        shutil.rmtree(old)
    for name in sorted(used):
        folder = LOGOS / f"brand-{name}.imageset"
        folder.mkdir()
        (folder / f"{name}.svg").write_text(icons.svg(name), encoding="utf-8", newline="\n")
        contents = {"images": [{"filename": f"{name}.svg", "idiom": "universal"}],
                    "info": {"author": "xcode", "version": 1},
                    "properties": {"preserves-vector-representation": True, "template-rendering-intent": "template"}}
        (folder / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n", encoding="utf-8", newline="\n")


def unique(values):
    return list(dict.fromkeys(values))


def build(icons):
    fixes = json.loads((ROOT / "scripts/site_corrections.json").read_text(encoding="utf-8"))
    removed = set(fixes["remove_websites"])
    sites = {name: {"names": [], "websites": [info["domain"], *info.get("additional-domains", [])]}
             for name, info in directory()}

    for name, fix in fixes["sites"].items():
        folded = [n for n in [name, *fix.get("from", [])] if n in sites]
        if fix.get("from") and not set(fix["from"]) <= set(folded):
            sys.exit(f"{name}: the directory no longer has {fix['from']}. Check site_corrections.json.")
        entries = {n: sites.pop(n) for n in folded}
        site = {
            "names": unique([n for n in folded if n != name] + fix.get("names", [])),
            "websites": fix.get("websites") or unique(w for e in entries.values() for w in e["websites"]),
        }
        if not site["websites"]:
            sys.exit(f"{name}: not in the directory, so site_corrections.json must give its websites.")
        if "icon" in fix:
            site["slug"] = fix["icon"]
        sites[name] = site

    out, used, refused = [], set(), {}
    for name, site in sorted(sites.items(), key=lambda kv: kv[0].lower()):
        websites = [w.lower() for w in site["websites"] if w.lower() not in removed]
        bad = [w for w in websites if not HOST.fullmatch(w) or w.startswith("www.")]
        if bad:
            print(f"left out, not a plain host: {name}: {bad}", file=sys.stderr)
        websites = unique(w for w in websites if w not in bad)
        if websites:
            entry = {"name": name, "websites": websites}
            if site["names"]:
                entry["names"] = site["names"]
            if "slug" in site:  # Chosen by hand. Null means no logo.
                icon = site["slug"] and icons.by_slug.get(site["slug"])
                if site["slug"] and not icon:
                    sys.exit(f"{name}: Simple Icons has no {site['slug']}.")
            else:
                icon = icons.find([name]) or icons.find(site["names"])  # Its own name first.
            if icon:
                license = icon.get("license", {}).get("type")
                if license in (None, "CC0-1.0"):
                    color = icon["hex"].upper()
                    entry["icon"] = {"slug": icon["slug"], "color": color,
                                     "ink": contrast(color, INK) > contrast(color, "FFFFFF")}
                    used.add(icon["slug"])
                else:
                    refused[name] = license
            out.append(entry)
    write_logos(icons, used)
    for name, license in refused.items():
        print(f"no logo, license is {license}: {name}")
    print(f"{len(used)} logos written")
    return {"exactOnly": sorted(fixes["exact_only"]), "sites": out}


data = build(Icons())
line = lambda value: json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
OUT.parent.mkdir(parents=True, exist_ok=True)
# One site to a line, so a re-run gives a diff a person can read.
OUT.write_text('{"exactOnly":%s,\n"sites":[\n%s\n]}\n' % (line(data["exactOnly"]), ",\n".join(map(line, data["sites"]))),
               encoding="utf-8", newline="\n")
print(f"{len(data['sites'])} sites written to {OUT.relative_to(ROOT)}")
