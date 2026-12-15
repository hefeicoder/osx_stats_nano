"""Build the public GitHub Pages files from the docs and release measurements."""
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
# Measured versions are independent of the latest release.
NANO, AIR, STATS = "1.0.14", "1.7", "3.1.4"
VERSIONS = {"Nano": NANO, "AirStats": AIR, "Stats": STATS}
RAW = SITE.parent / "benchmarks" / f"nano-v{NANO}-airstats-v{AIR}-stats-v{STATS}.csv"
ARCHIVE = RAW.with_name("nano-v1.0.12-stats-v3.1.4.csv")
METRICS = ("cpu_percent", "footprint_mib", "cpu_power_mw")

# Only the homepage has translated versions. All other paths stay in English.
HOMES = {"en": "", "zh-CN": "zh/", "ja": "ja/", "de": "de/", "fr": "fr/", "es": "es/"}
GUIDES = [
    ("compare/stats/", "compare", "Nano vs. AirStats vs. Stats | Mac Menu Bar Monitors",
     "Compare the default readings, refresh rates, CPU use, memory and CPU power of three open-source Mac menu bar monitors on an M1 Max."),
    ("benchmarks/", "benchmarks", "Mac Menu Bar Benchmarks | Nano vs. AirStats vs. Stats",
     "How much CPU and memory does a Mac menu bar monitor use? See all 15 runs on Apple Silicon, "
     "download the samples and reproduce the test."),
    ("install/", "install", "Install OSX Stats Nano on macOS | Homebrew or DMG",
     "Install OSX Stats Nano on macOS 13 or later with one Homebrew command or a DMG. Learn how to launch, update and uninstall Nano."),
]


def measurements(raw=RAW):
    """Summarize each run independently, then take the median of five runs per app."""
    samples = defaultdict(list)
    with raw.open() as f:
        for row in csv.DictReader(f):
            key = int(row.pop("trial")), int(row.pop("position")), row.pop("app")
            samples[key].append({k: float(v) for k, v in row.items()})

    apps = list(VERSIONS)
    order = []
    for trial in range(1, 6):
        order.extend((trial, position, app) for position, app in enumerate(apps, 1))
        apps = apps[1:] + apps[:1]
    if set(samples) != set(order):
        raise ValueError("Expected five rounds in rotating launch order")
    runs = {}
    for trial, position, app in order:
        rows = samples[trial, position, app]
        if len(rows) != 31 or any(not 0 <= row["seconds"] - i <= 0.8 for i, row in enumerate(rows)):
            raise ValueError(f"Incomplete sampling window for {app} in round {trial}")
        metrics = summarize(rows)
        for key in METRICS:
            value = metrics[key]
            if value is None or not math.isfinite(value) or value <= 0:
                raise ValueError(f"Invalid {key} for {app} in round {trial}")
        runs[trial, app] = metrics

    medians = {
        app: {key: statistics.median(runs[i, app][key] for i in range(1, 6)) for key in METRICS}
        for app in VERSIONS
    }
    return medians, runs


def format_measurements(results, lang):
    def display(value, unit, digits):
        number = f"{value:.{digits}f}"
        if lang in ("de", "fr", "es"):
            number = number.replace(".", ",")
            unit = "\u00a0" + unit.strip()
        if lang == "fr":
            unit = unit.replace("MiB", "Mio")
        return number + unit

    rows = []
    values = {}
    for app, version in VERSIONS.items():
        metrics = results[app]
        cpu = display(metrics["cpu_percent"], "%", 3)
        mem = display(metrics["footprint_mib"], " MiB", 1)
        power = display(metrics["cpu_power_mw"], " mW", 3)
        rows.append(f'<tr><th scope="row">{app} <small>{version}</small></th>'
                    f'<td>{cpu}</td><td>{mem}</td><td>{power}</td></tr>')
        if app == "Nano":
            values.update(cpu_value=cpu, mem_value=mem, power_value=power)
    return dict(values, median_rows="".join(rows))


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
        if key.endswith("_answer") or key in (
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
                  SITE.parent / "screenshots/layouts.png", RAW, ARCHIVE):
        shutil.copyfile(asset, OUT / asset.name)
    layout = Template((SITE / "layout.html").read_text())
    comparison = Template((SITE / "comparison.html").read_text())
    results, runs = measurements()
    rows = "".join(
        f'<tr><th scope="row">{trial} · {app}</th>' +
        "".join(f"<td>{metrics[key]:.3f}</td>" for key in METRICS) + "</tr>"
        for (trial, app), metrics in runs.items()
    )
    common = dict(repo=REPO, base=BASE, raw=RAW.name, nano=NANO, air=AIR, stats=STATS, rows=rows)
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
        context = {**values, **text, "root": root}
        context["comparison"] = comparison.substitute(context)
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
