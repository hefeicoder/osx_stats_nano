# Nano vs. Stats on Apple Silicon

How much CPU time, memory and CPU power do the two apps use when you leave their default widgets in the menu bar?

[Raw results (CSV)](nano-v1.0.12-stats-v3.1.4.csv) · [Reproduce the benchmark](#reproduce-the-benchmark)

## Results

| Metric | Nano 1.0.12 | Stats 3.1.4 | Reduction with Nano |
| --- | ---: | ---: | ---: |
| CPU (% of one core) | 0.408 | 1.958 | 79% |
| Physical footprint (MiB) | 13.737 | 34.471 | 60% |
| Process CPU power (mW) | 3.106 | 16.628 | 81% |

Each app’s column reports the median of five trials. The percentages use unrounded values. The apps monitor different things at different rates, so these results describe the experience with each app's defaults. They cannot isolate the cost of a particular widget.

### All five trials

| Trial | Launched first | Nano CPU (%) | Stats CPU (%) | Nano memory (MiB) | Stats memory (MiB) | Nano CPU power (mW) | Stats CPU power (mW) |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | Nano | 0.392 | 2.017 | 13.580 | 33.971 | 2.587 | 16.437 |
| 2 | Stats | 0.414 | 1.801 | 13.908 | 34.596 | 3.106 | 17.029 |
| 3 | Nano | 0.393 | 1.944 | 13.830 | 34.471 | 3.265 | 17.641 |
| 4 | Stats | 0.468 | 2.001 | 13.705 | 34.049 | 3.237 | 16.628 |
| 5 | Nano | 0.408 | 1.958 | 13.737 | 34.487 | 2.920 | 16.112 |

## Setup

Measured December 13, 2026, on one MacBook Pro with an Apple M1 Max (10 CPU cores), 64 GiB of unified memory and macOS 26.3 (25D125). The Mac ran on AC power with two awake displays, one at 1× and one at 2×. Both menus stayed closed during sampling.

We copied the unmodified apps from their official DMGs and verified both downloads against the SHA-256 digests published with the releases.

| Release | Default widgets | Default reader intervals |
| --- | --- | --- |
| [OSX Stats Nano 1.0.12](https://github.com/hefeicoder/osx_stats_nano/releases/tag/v1.0.12) | CPU, memory and GPU rings, network transfer rates | CPU, memory and network every 2 s, GPU every 6 s |
| [Stats 3.1.4](https://github.com/exelban/stats/releases/tag/v3.1.4) | CPU, RAM and disk mini widgets, network speed and battery | Standard readers default to 1 s, battery usage to 5 s |

Nano used a fresh copy of its [default configuration](https://github.com/hefeicoder/osx_stats_nano/blob/v1.0.12/Sources/AppConfig.swift) in each trial. Stats completed its first launch before sampling and reused its preferences between runs, with no module, widget or polling overrides. Its bundled defaults match the [Default preset](https://github.com/exelban/stats/blob/v3.1.4/Stats/Views/Setup.swift#L224-L233). See the [Stats reader defaults](https://github.com/exelban/stats/blob/v3.1.4/Kit/module/reader.swift) and [battery reader](https://github.com/exelban/stats/blob/v3.1.4/Modules/Battery/readers.swift#L15-L27). These are configured intervals. Actual redraw frequency depends on the readings and macOS.

## Measurement method

For each trial we launched fresh processes together, alternating launch order. After at least 15 seconds of warmup, the [sampler](../../tools/perf/measure.py) read both processes in the same 60-second window, once per second. The 61 observations per app include both endpoints. We stopped the two test processes between trials. We included all five trials.

The [macOS process counters](../../tools/perf/usage.c) cover each app's main process. No persistent app helpers were observed at the measurement boundaries. WindowServer, other shared services and short-lived child processes are outside those counters. An existing Nano instance remained running in the background throughout and was excluded from both measured groups.

For each app and trial, use the actual elapsed time between the first and last rows.

- **CPU** is the increase in user plus system CPU seconds divided by elapsed seconds, multiplied by 100. One fully occupied core is 100%.
- **Memory** is the median of the 61 physical footprint samples, in MiB (1,048,576 bytes). This is memory charged to the process, including compressed memory. RSS is a separate counter.
- **CPU power** is the change in process CPU energy in nanojoules divided by elapsed seconds and by 1,000,000, in milliwatts. This is an estimate. It excludes display, GPU and other system power. It cannot predict battery life. If the counter is unavailable or invalid, omit the power comparison.
- **Reduction** is `100 × (1 − median(Nano) / median(Stats))` for each metric across the five trials, rounded to the nearest whole percent.

These short runs measure steady menu bar monitoring. They do not cover app startup, open dashboards, sustained heavy workloads or multi-day memory growth. Hardware, connected displays, network traffic and background activity can change the results.

## Reproduce the benchmark

1. Use a logged-in Apple Silicon Mac with Python 3.9 or newer and the Xcode Command Line Tools. Download the two linked releases and check their versions. Use a fresh account or unmodified preferences. Complete Stats setup with **Default** and leave Nano's generated configuration unchanged.
2. Close both test apps. Launch Nano first on odd trials and Stats first on even trials. Keep both menus closed and the displays awake. Identify the exact test processes with `pgrep -x OSXStatsNano` and `pgrep -x Stats`. If several copies are running, confirm each path with `ps -p PID -o command=`.
3. From the repo root, replace the two example PIDs and run the following command for each pair. Use a new output file each time. The sampler reads existing processes and leaves them running.

```sh
python3 tools/perf/measure.py --attach Nano=123 --attach Stats=456 \
  --warmup 15 --duration 60 --out .build/perf/pair-1.json
```

4. Quit the test copies, restart them in the next order and repeat until you have five pairs. Each JSON file has the measurements under `results.<app>.samples` and the per-trial summary under `results.<app>.metrics`. The linked CSV combines the samples by trial and app, omitting local process IDs. CPU time and energy are cumulative, so a counter can stay flat between polls.
5. To check the published numbers directly from the CSV, run this from the repo root. It uses the same metric definitions as the live sampler.

```sh
python3 -B - <<'PY'
import csv, statistics, sys
from collections import defaultdict
sys.path.insert(0, "tools/perf")
from measure import summarize

samples = defaultdict(list)
with open("docs/benchmarks/nano-v1.0.12-stats-v3.1.4.csv") as f:
    for row in csv.DictReader(f):
        key = row.pop("app"), int(row.pop("trial"))
        samples[key].append({k: float(v) for k, v in row.items()})
trials = {key: summarize(rows) for key, rows in samples.items()}
for metric in ("cpu_percent", "footprint_mib", "cpu_power_mw"):
    nano, stats = (statistics.median(trials[app, i][metric] for i in range(1, 6))
                   for app in ("Nano", "Stats"))
    print(metric, nano, stats, f"{100 * (1 - nano / stats):.0f}%")
PY
```
