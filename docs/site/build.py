"""Build the public GitHub Pages files from the docs and paired measurements."""
import csv
import json
import math
import re
import shutil
import statistics
import sys
from collections import defaultdict
from html import escape
from pathlib import Path
from string import Template

SITE = Path(__file__).resolve().parent
ROOT = SITE.parents[1]
sys.path.insert(0, str(ROOT / "tools/perf"))
from measure import summarize

OUT = ROOT / ".build/site"
BASE = "https://hefeicoder.github.io/osx_stats_nano/"
REPO = "https://github.com/hefeicoder/osx_stats_nano"
NANO, STATS = "1.0.12", "3.1.4"  # Measured versions, independent of the latest release.
RAW = SITE.parent / "benchmarks" / f"nano-v{NANO}-stats-v{STATS}.csv"

# Only the homepage has translated versions. All other paths stay in English.
HOMES = {"en": "", "zh-CN": "zh/", "ja": "ja/", "de": "de/", "fr": "fr/", "es": "es/"}
GUIDES = [
    ("compare/stats/", "compare", "A Lightweight Stats Alternative for Mac | OSX Stats Nano",
     "Looking for a lightweight Stats alternative for Mac? Compare default widgets, refresh rates, CPU use, memory and CPU power with five paired trials on an M1 Max."),
    ("benchmarks/", "benchmarks", "Mac Menu Bar System Monitor Benchmarks | Nano vs. Stats",
     "How much CPU and RAM does a Mac menu bar monitor use? Compare Nano and Stats on Apple Silicon, "
     "see all five trials and download the raw data."),
    ("install/", "install", "Install OSX Stats Nano on macOS | Homebrew or DMG",
     "Install OSX Stats Nano on macOS 13 or later with one Homebrew command or a DMG. Learn how to launch, update and uninstall Nano."),
]


def measurements():
    """Use the same per-trial metrics and median reduction as the published study."""
    samples = defaultdict(list)
    with RAW.open() as f:
        for row in csv.DictReader(f):
            key = row.pop("app"), int(row.pop("trial"))
            samples[key].append({k: float(v) for k, v in row.items()})

    apps = ("Nano", "Stats")
    numbers = range(1, 6)
    if set(samples) != {(a, i) for a in apps for i in numbers}:
        raise ValueError("Expected five paired trials")
    trials = {}
    for i in numbers:
        times = [[r["seconds"] for r in samples[a, i]] for a in apps]
        if len(times[0]) != 61 or times[0] != times[1] or abs(times[0][-1] - times[0][0] - 60) > 0.8:
            raise ValueError(f"Unmatched or incomplete samples in trial {i}")
        for a in apps:
            metrics = summarize(samples[a, i])
            if metrics["cpu_power_mw"] is None:
                raise ValueError(f"Missing power measurements for {a} in trial {i}")
            trials[a, i] = metrics

    metrics = [("cpu", "cpu_percent", "%"), ("mem", "footprint_mib", " MiB"),
               ("power", "cpu_power_mw", " mW")]
    results = {}
    for name, key, unit in metrics:
        nano, stats = (statistics.median(trials[a, i][key] for i in numbers) for a in apps)
        if not (math.isfinite(stats) and stats > 0):
            raise ValueError(f"Invalid reference value for {key}")
        ratio = 100 * nano / stats
        if not 0 < ratio < 100:
            raise ValueError(f"Review the reduction claim for {key}")
        results[name] = (nano, stats, ratio, unit)
    rows = "".join(
        f'<tr><th scope="row">{i}</th><td>{"Nano" if i % 2 else "Stats"}</td>' +
        "".join(f"<td>{trials[a, i][key]:.3f}</td>" for _, key, _ in metrics for a in apps) + "</tr>"
        for i in numbers
    )
    return results, rows


def format_measurements(results, lang):
    # Localize visible numbers only. CSS percentages and version strings keep their dots.
    def display(value, unit, digits):
        number = f"{value:.{digits}f}"
        if lang in ("de", "fr", "es"):
            number = number.replace(".", ",")
            unit = "\u00a0" + unit.strip()
        if lang == "fr":
            unit = unit.replace("MiB", "Mio")
        return number + unit

    data = {}
    charts = []
    for name, (nano, stats, ratio, unit) in results.items():
        data[name] = display(100 - ratio, "%", 0)
        data[name + "_value"] = display(nano, unit, 1 if name == "mem" else 2)
        bars = "".join(
            f'<div class="bar"><span>{a}</span><div><i style="width:{width:.3f}%"></i></div>'
            f'<b>{display(value, unit, 3)}</b></div>'
            for a, width, value in (("Nano", ratio, nano), ("Stats", 100, stats))
        )
        charts.append(f'<section class="metric {name}"><h3>$chart_{name}</h3>{bars}</section>')
    data["charts"] = Template("".join(charts))
    return data


def load_locales():
    locales = {lang: json.loads((SITE / "locales" / f"{lang}.json").read_text(encoding="utf-8"))
               for lang in HOMES}
    english = locales["en"]

    # Allow word order to vary, but keep measurements and link destinations intact.
    def tokens(message):
        return sorted(re.findall(r"\$[a-z_]+|\]\([a-z_]+\)", message))

    for lang, messages in locales.items():
        if messages.keys() != english.keys():
            raise ValueError(f"{lang} translation keys differ: {messages.keys() ^ english.keys()}")
        for key, text in messages.items():
            if not text.strip() or tokens(text) != tokens(english[key]):
                raise ValueError(f"Empty translation or mismatched placeholders in {lang}.{key}")
    return locales


def translate(messages, values, root):
    """Escape localized text, allowing only **emphasis** and [links](named_target)."""
    links = {"install": root + "install/", "advanced": root + "install/#advanced",
             "benchmark": root + "benchmarks/", "compare": root + "compare/stats/",
             "preview": "#layouts", "source": REPO + "/tree/main/Sources"}

    def link(match):
        label, target = match.groups()
        return f'<a href="{links[target]}">{label}</a>'

    result = {}
    for key, message in messages.items():
        text = escape(Template(message).substitute(values))
        if key.endswith("_answer") or key.startswith("chart_") or key in (
                "hero_lead", "layouts_compact", "layouts_icon"):
            text = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", text)
            text = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", link, text)
        result[key] = text
    return result


def language_links(locales, lang, root):
    alternates = "".join(
        f'\n  <link rel="alternate" hreflang="{code}" href="{BASE}{path}">'
        for code, path in {**HOMES, "x-default": HOMES["en"]}.items())
    choices = []
    for code, path in HOMES.items():
        current = ' aria-current="page"' if code == lang else ""
        name = escape(locales[code]["language"])
        choices.append(f'<a lang="{code}" hreflang="{code}" href="{root}{path}"{current}>{name}</a>')
    label = escape(locales[lang]["language_menu"])
    active = escape(locales[lang]["language"])
    picker = (f'\n      <details class="languages"><summary aria-label="{label} · {active}">'
              '<svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" '
              'fill="none" stroke="currentColor" stroke-width="1.7">'
              '<circle cx="12" cy="12" r="10"/><ellipse cx="12" cy="12" rx="4" ry="10"/>'
              '<path d="M2 12h20"/></svg>'
              f'<span>{active}</span></summary><div>{"".join(choices)}</div></details>')
    return alternates, picker


def build():
    OUT.mkdir(parents=True, exist_ok=True)
    for asset in (SITE / "style.css", SITE / "copy.js", ROOT / "icon.png",
                  SITE.parent / "screenshots/layouts.png", RAW):
        shutil.copyfile(asset, OUT / asset.name)
    layout = Template((SITE / "layout.html").read_text())
    results, rows = measurements()
    common = dict(repo=REPO, base=BASE, raw=RAW.name, nano=NANO, stats=STATS, rows=rows)
    app = {"@context": "https://schema.org", "@type": "SoftwareApplication",
           "name": "OSX Stats Nano", "url": BASE, "image": BASE + "icon.png",
           "operatingSystem": "macOS 13 or later", "applicationCategory": "UtilitiesApplication",
           "license": REPO + "/blob/main/LICENSE", "downloadUrl": REPO + "/releases/latest",
           "offers": {"@type": "Offer", "price": "0", "priceCurrency": "USD"}}
    locales = load_locales()
    pages = [(path, "index", lang, None, None) for lang, path in HOMES.items()]
    pages.extend((path, source, "en", title, description) for path, source, title, description in GUIDES)
    for path, source, lang, title, description in pages:
        root = "../" * path.count("/") or "./"
        values = {**common, **format_measurements(results, lang)}
        text = translate(locales[lang], values, root)
        home = HOMES[lang]
        links = []
        for url, page, *_ in [(home, "index"), *GUIDES]:
            current = ' aria-current="page"' if url == path else ""
            label = text["nav_" + page]
            links.append(f'<a href="{root}{url}"{current}>{label}</a>')
        alternates = languages = structured = ""
        if source == "index":
            alternates, languages = language_links(locales, lang, root)
            structured = f'<script type="application/ld+json">{json.dumps(dict(app, url=BASE + path))}</script>'
        else:
            text.update(title=escape(title), description=escape(description))
        context = {**values, **text, "root": root, "charts": values["charts"].substitute(text)}
        body = Template((SITE / f"{source}.html").read_text()).substitute(context)
        html = layout.substitute(context, home=root + home, lang=lang, canonical=BASE + path,
                                 alternates=alternates, languages=languages, structured=structured,
                                 nav="".join(links), body=body)
        folder = OUT / path
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "index.html").write_text(html)

    urls = "".join(f"  <url><loc>{BASE}{path}</loc></url>\n" for path, *_ in pages)
    (OUT / "sitemap.xml").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
        + urls + "</urlset>\n")
    print(f"Built {len(pages)} pages in {OUT}")


if __name__ == "__main__":
    build()
