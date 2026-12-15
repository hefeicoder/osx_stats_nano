# Nano vs. AirStats vs. Stats on Apple Silicon

How much CPU time, memory and CPU power does each monitor use while its readings are visible in the menu bar?

[Median results](../../README.md#how-lightweight-is-nano) · [All 15 runs](https://hefeicoder.github.io/osx_stats_nano/benchmarks/) · [Raw samples (CSV)](nano-v1.0.14-airstats-v1.7-stats-v3.1.4.csv)

Nano had the lowest median for each metric on this Mac. Its CPU use and CPU power varied enough to overlap with AirStats across runs.

## Setup

Measured December 14, 2026 on a MacBook Pro with a 10-core Apple M1 Max, 64 GiB of unified memory and macOS 26.3 (25D125). The Mac ran on AC power with only its built-in 3456 × 2234 Retina display active. The menus stayed closed. Background activity and network traffic varied during normal use.

| Release | Readings | Configured intervals |
| --- | --- | --- |
| [Nano 1.0.14](https://github.com/hefeicoder/osx_stats_nano/releases/tag/v1.0.14) | Compact rings with CPU, memory, GPU and network speeds | CPU, memory and network every 2 s, GPU every 6 s |
| [AirStats 1.7](https://github.com/byrencheema/airstats/releases/tag/v1.7) | CPU usage, CPU temperature, GPU and battery | Base interval of 2 s, timing varies by sensor |
| [Stats 3.1.4](https://github.com/exelban/stats/releases/tag/v3.1.4) | CPU, memory, disk, network and battery | Standard readers every 1 s, battery usage every 5 s |

Each app kept its own default readings and refresh rates. We used the Homebrew build of Nano and launched AirStats (build 12) and Stats from their verified release disk images. Nano used a fresh default configuration. We disabled login registration and automatic update checks for AirStats. We skipped Stats’ onboarding and enabled **Combine modules** because the notch hid one of its five separate items. Grouping can affect rendering cost.

See the [Nano configuration](https://github.com/hefeicoder/osx_stats_nano/blob/v1.0.14/Sources/AppConfig.swift), [AirStats settings](https://github.com/byrencheema/airstats/blob/v1.7/Sources/AirStatKit/Settings/Settings.swift), [Stats defaults](https://github.com/exelban/stats/blob/v3.1.4/Stats/Views/Setup.swift#L218-L233), [standard reader](https://github.com/exelban/stats/blob/v3.1.4/Kit/module/reader.swift) and [battery reader](https://github.com/exelban/stats/blob/v3.1.4/Modules/Battery/readers.swift#L15-L27). Actual redraw frequency can vary.

## Protocol

We ran one monitor at a time so all its readings would fit. Each run started a new process. After 12 seconds of warmup, the [sampler](../../tools/perf/measure.py) read the main process once per second for 30 seconds. We checked for the expected on-screen menu bar slot every five seconds using Control Center window dimensions. We quit the app between runs.

| Round | First | Second | Third |
| --- | --- | --- | --- |
| 1, 4 | Nano | AirStats | Stats |
| 2, 5 | AirStats | Stats | Nano |
| 3 | Stats | Nano | AirStats |

The CSV includes all five rounds. Group by `trial` (round), `position` (launch order) and `app`. Each run has 31 samples including both endpoints, for 465 observations. Use the elapsed time between the first and last sample of each run.

- **CPU** is the change in user plus system CPU seconds divided by elapsed seconds, multiplied by 100. One fully occupied core is 100%.
- **Memory** is the median physical footprint during a run, including compressed memory, in MiB (1,048,576 bytes). RSS is a separate counter.
- **CPU power** estimates average process CPU power in mW. Divide the change in CPU energy in nanojoules by elapsed seconds and by 1,000,000. This excludes display, GPU and other system power. It cannot predict battery life.

We took the median of each metric across the five runs per app, then rounded the displayed values. The [macOS counters](../../tools/perf/usage.c) exclude other processes such as widgets, helpers, Control Center and WindowServer. These short runs do not measure startup, open menus or long-term memory growth. Workloads differ across apps. Different hardware, displays and settings may change the results.

The [earlier Nano vs. Stats study](nano-vs-stats.md) used Nano 1.0.12, two displays and simultaneous 60-second runs. Its data stays separate.

## Reproduce the benchmark

1. Use a logged-in Apple Silicon Mac with Python 3.9+ and the Xcode Command Line Tools. Clone this repository and use the three release versions above with fresh preferences. Use the Stats default preset and enable **Combine modules**. Follow the configuration notes above.
2. Start one app in the order shown. Keep its menu closed and confirm all its items remain visible. Find the main process ID with `pgrep -x OSXStatsNano`, `pgrep -x AirStats` or `pgrep -x Stats`. Check that only one copy is running.
3. From the repository root, start sampling promptly. Replace `123` with the process ID. Update the app label and output path for each run.

   ```sh
   python3 tools/perf/measure.py --attach Nano=123 \
     --warmup 12 --duration 30 --out .build/perf/nano-1.json
   ```

4. Quit the app and repeat for the remaining runs. Take the median of the five per-run values for each metric. If the sampler reports missing CPU power, leave that metric out.

## Verify the table

Run this from the repository root to recalculate the medians from the published CSV. This step needs only Python.

```sh
python3 -B - <<'PY'
import sys
sys.path.insert(0, "docs/site")
from build import measurements

medians, runs = measurements()
for app, m in medians.items():
    print(f"{app}: {m['cpu_percent']:.3f}%  {m['footprint_mib']:.1f} MiB  {m['cpu_power_mw']:.3f} mW")
PY
```
