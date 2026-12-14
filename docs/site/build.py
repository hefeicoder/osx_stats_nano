"""Build the public GitHub Pages files from the docs and paired measurements."""
import csv
import json
import math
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

# URL path, source, navigation label, page title, search description.
PAGES = [
    ("", "index", "Overview", "Ultra-Lightweight Mac Menu Bar System Monitor | OSX Stats Nano",
     "Monitor CPU, RAM, GPU and network speed in your Mac menu bar. Free and open source. "
     "Nano used $cpu_value of one CPU core and $mem_value in our M1 Max benchmark."),
    ("compare/stats/", "compare", "Nano vs. Stats", "A Lightweight Stats Alternative for Mac | OSX Stats Nano",
     "Looking for a lightweight Stats alternative for Mac? Compare default widgets, refresh rates, CPU use, memory and CPU power with five paired trials on an M1 Max."),
    ("benchmarks/", "benchmarks", "Benchmarks", "Mac Menu Bar System Monitor Benchmarks | Nano vs. Stats",
     "How much CPU and RAM does a Mac menu bar monitor use? Compare Nano and Stats on Apple Silicon, "
     "see all five trials and download the raw data."),
    ("install/", "install", "Install", "Install OSX Stats Nano on macOS | Homebrew or DMG",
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

    metrics = [("cpu", "cpu_percent", "CPU", "%"), ("mem", "footprint_mib", "Memory", " MiB"),
               ("power", "cpu_power_mw", "CPU power", " mW")]
    data = {}
    charts = []
    for name, key, label, unit in metrics:
        nano, stats = (statistics.median(trials[a, i][key] for i in numbers) for a in apps)
        if not (math.isfinite(stats) and stats > 0):
            raise ValueError(f"Invalid reference value for {label}")
        ratio = 100 * nano / stats
        if not 0 < ratio < 100:
            raise ValueError(f"Review the reduction claim for {label}")
        data[name] = f"{100 - ratio:.0f}%"
        data[name + "_value"] = f"{nano:.{1 if name == 'mem' else 2}f}{unit}"
        bars = "".join(
            f'<div class="bar"><span>{a}</span><div><i style="width:{width:.3f}%"></i></div>'
            f'<b>{value:.3f}{unit}</b></div>'
            for a, width, value in (("Nano", ratio, nano), ("Stats", 100, stats))
        )
        adjective = "lower" if name == "power" else "less"
        charts.append(f'<section class="metric {name}"><h3><strong>{data[name]}</strong> '
                      f'{adjective} {label if name != "mem" else "memory"}</h3>{bars}</section>')
    data["charts"] = "".join(charts)
    data["rows"] = "".join(
        f'<tr><th scope="row">{i}</th><td>{"Nano" if i % 2 else "Stats"}</td>' +
        "".join(f"<td>{trials[a, i][key]:.3f}</td>" for _, key, _, _ in metrics for a in apps) + "</tr>"
        for i in numbers
    )
    return data


def build():
    OUT.mkdir(parents=True, exist_ok=True)
    for asset in (SITE / "style.css", SITE / "copy.js", ROOT / "icon.png",
                  SITE.parent / "screenshots/layouts.png", RAW):
        shutil.copyfile(asset, OUT / asset.name)
    layout = Template((SITE / "layout.html").read_text())
    common = dict(measurements(), repo=REPO, base=BASE, raw=RAW.name, nano=NANO, stats=STATS)
    app = {"@context": "https://schema.org", "@type": "SoftwareApplication",
           "name": "OSX Stats Nano", "url": BASE, "image": BASE + "icon.png",
           "operatingSystem": "macOS 13 or later", "applicationCategory": "UtilitiesApplication",
           "license": REPO + "/blob/main/LICENSE", "downloadUrl": REPO + "/releases/latest",
           "offers": {"@type": "Offer", "price": "0", "priceCurrency": "USD"}}
    for path, source, _, title, description in PAGES:
        root = "../" * path.count("/") or "./"
        links = []
        for url, _, label, *_ in PAGES:
            current = ' aria-current="page"' if url == path else ""
            links.append(f'<a href="{root}{url}"{current}>{label}</a>')
        body = Template((SITE / f"{source}.html").read_text()).substitute(common, root=root)
        description = Template(description).substitute(common)
        html = layout.substitute(common, root=root, title=escape(title), description=escape(description),
                                 canonical=BASE + path, nav="".join(links), body=body,
                                 structured="" if path else
                                 f'<script type="application/ld+json">{json.dumps(app)}</script>')
        folder = OUT / path
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "index.html").write_text(html)

    urls = "".join(f"  <url><loc>{BASE}{path}</loc></url>\n" for path, *_ in PAGES)
    (OUT / "sitemap.xml").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
        + urls + "</urlset>\n")
    print(f"Built {len(PAGES)} pages in {OUT}")


if __name__ == "__main__":
    build()
