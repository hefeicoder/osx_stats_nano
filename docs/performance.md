# Measuring Nano

## Release benchmark

See [Nano 1.0.14 vs. AirStats 1.7 vs. Stats 3.1.4](benchmarks/nano-vs-airstats-vs-stats.md)
for the current comparison, [one-second samples](benchmarks/nano-v1.0.14-airstats-v1.7-stats-v3.1.4.csv)
and reproduction steps. The [earlier two-display study](benchmarks/nano-vs-stats.md)
uses Nano 1.0.12 and a different protocol.

### Earlier Nano baseline

On an Apple M1 Max running macOS 26.3, Nano averaged **0.43% of one CPU core**
and had a **13.3 MiB median physical footprint**. This was a fresh, optimized
build of [#13](https://github.com/hefeicoder/osx_stats_nano/pull/13) without the
test probe. The default widgets were active and the dropdown stayed closed.

The [one-second samples](benchmark-pr13.csv) cover 60 seconds after a 10-second
warmup. CPU is the change in process CPU time divided by elapsed time, expressed
as a percentage. Memory is the median physical footprint across the samples.
These figures describe one run. Display setup, uptime and settings can affect
usage. See [attach mode](#compare-installed-apps) to measure your own copy.

## Run the benchmark suite

Use a logged-in Mac with the menu bar visible, the display awake, Python 3.9+ and Swift 5.9+.
Run from the checkout root. The sampler uses the macOS SDK and Python standard library.

```sh
python3 tools/perf/measure.py --out .build/perf/base.json
# Make one change, keep the machine and display setup the same, then repeat.
python3 tools/perf/measure.py --baseline .build/perf/base.json --out .build/perf/change.json
```

The runner compiles the app sources with Swift optimization and a test-only probe.
Each scenario starts a fresh process with built-in defaults. The test bypasses the user's
config file and closes only the process it launched. A second menu item may appear.
The test probe counts real polls, draws and item creation. It adds a main queue callback
per poll. Use attach mode for numbers from uninstrumented releases.

## Compare a change with repeated trials

Use the same probe, settings, power source, displays and machine throughout.
For a quick rendering experiment, export the original sources once and alternate
them with the current checkout. Replace `HEAD` with a fixed commit if needed.

```sh
reference=$(mktemp -d)
git archive HEAD Sources | tar -x -C "$reference"
python3 tools/perf/measure.py --compare-source "$reference" --scenario redraw \
  --trials 3 --warmup 10 --duration 30 --label "original vs candidate" \
  --out .build/perf/redraw.json
```

Repeat with `--scenario normal` before drawing conclusions about everyday use.
Omit `--scenario` to include simulated wakes. Each build compiles once. Each trial
launches a fresh process, reversing order on alternate pairs (AB, BA, AB).
`--trials` also works with a saved `--baseline` of the same trial count and with
`--attach`, where each window samples the same running processes after warmup.

The default is one trial. With multiple trials, each scenario's `metrics` holds
per-metric medians and `trials` retains each run with its raw samples. A paired
report includes `reference` and a candidate-minus-reference `delta`. Compare the
medians for relative limits. Every candidate trial must pass absolute budgets
and all processes must pass liveness checks. Inspect the spread before claiming
a win. Check for visual changes and verify that the polling intervals and
amount of work are comparable.

## Workloads

Each run warms up for 10 seconds and then samples once per second for 60 seconds.
Use `--scenario normal`, `--scenario redraw` or `--scenario wake` to run one.
For a longer check, use `--duration 3600` with the same warmup.

| Scenario | What happens |
| --- | --- |
| normal | The actual monitors run at default intervals. Leave the menu closed. |
| redraw | A timer also feeds changing snapshots to the real menu bar view at 30 Hz. This tests rendering under load. |
| wake | Once per second the test posts a wake notification inside its own process. This exercises the poller restart path. It does not put the computer to sleep or reconnect displays. |

The redraw probe uses a strict dispatch timer on the main queue. It reports the
number of updates it delivered and actual AppKit draws separately in `redraw_window`,
excluding warmup. AppKit can combine updates into a single draw. The stress run
requires at least 24 updates and 15 draws per second on average.

All scenarios require live polling, a rendered item and exactly one status item creation.
The stress tests also check that redraws or wake events continue. An invisible menu bar,
sleep, an overloaded runner or a vanished process can invalidate the measurement.

## Metrics and decisions

The external sampler reads `proc_pid_rusage` counters. MiB means 1,048,576 bytes.
The JSON includes per-second samples, summaries, and candidate minus baseline deltas when supplied.

| Metric | Definition |
| --- | --- |
| footprint_mib | Median physical footprint charged to the process, including compressed memory |
| growth_mib | Median of the last quarter minus the first quarter after warmup, in MiB |
| peak_mib / lifetime_peak_mib | Largest sampled footprint / kernel high-water mark including startup. Only freshly launched Nano uses the latter for gating. |
| rss_mib | Median resident size. Reported separately because shared mappings and compression affect it. |
| cpu_percent | User plus system CPU time converted from Mach ticks, divided by elapsed time. 100% means one core. |
| cpu_power_mw | Average CPU power attributed to the measured processes, in milliwatts, when available |
| interrupt_wakeups_s / idle_wakeups_s | Interrupt and package-idle wakeup deltas per second. Neither directly measures battery life. |
| disk_write_kib_s | Kernel-accounted disk bytes written per second divided by 1024 |

The external sampler uses the change in `ri_energy_nj` over elapsed seconds,
divided by 1,000,000. Unsupported, flat or decreasing counters yield `null`.
A group needs usable counters from every process. Missing estimates are excluded
from deltas. CPU power is diagnostic only. It excludes work charged to other
processes such as WindowServer and cannot predict battery life. Compare on the
same physical Mac. Virtual runners may lack energy counters.

[Budgets](../tools/perf/budgets.json) specify absolute ceilings and allowed increases in
the same units. CPU increases use percentage points. Both limits must pass. RSS,
sampled peak and package-idle wakeups are diagnostic. Small increases within the
tolerances are possible. The initial limits are engineering guardrails based on one
Mac and need calibration across runners.

For an optimization loop, keep the original baseline fixed. Match the OS, chip,
scenario, durations, number of displays and background workload. Alternate run order
and repeat at least three times before claiming a small win. Read stdout as JSON or
save the full report with `--out`. Exit 0 means pass, 1 means a budget violation, and
2 means an invalid run. Check the tests and visual output before accepting any change.

GitHub Actions reports two independent checks on each PR. PR and release checks
run one trial per scenario. For repeated measurements on a hosted Mac, use
**Actions → Nano CI → Run workflow** and choose one, three or five trials.
Manual runs check the selected revision against absolute budgets.

- **Nano functional tests** runs Swift unit and AppKit integration tests, builds
  the release without the probe, and tests the Python sampler. Coverage includes
  mixed polling deadlines, hidden metrics, menu updates from a temporary config
  and offscreen rendering in light and dark appearances.
- **Nano resource budgets** measures the app in 30-second windows. The wake
  counter tracks notifications handled by the app delegate.

Once the base branch includes the probe, the resource check builds both versions
on the same runner. The first
PR only checks absolute budgets. A maintainer should record the reason and measured
cost on the PR before applying the `performance-tradeoff` label. The label allows
a change in budgets and exempts the PR from relative checks. Absolute limits and
liveness checks still apply. Remove the label when the proposed tradeoff changes.
For merge enforcement, require both checks on the target branch.

## Compare installed apps

Use Activity Monitor to identify each process. Replace the example PIDs below,
including any helper processes in the same group.

```sh
python3 tools/perf/measure.py --attach Nano=123 --attach Other=456,457 \
  --duration 300 --label "Versions, enabled widgets, intervals and workload" \
  --out .build/perf/comparison.json
```

Attach mode reads both groups during the same window and never starts or stops them.
Group totals sum the supplied PIDs. Include all relevant helpers and avoid double
counting shared services. Use comparable versions, uptime, warmup, refresh rates,
widgets and menu state. Report the settings and raw samples alongside any comparison.
Costs in WindowServer and other system services are outside the measured process.
Review labels and PIDs before publishing.

## Investigating long-running memory

On an M1 Max with macOS 26.3, one long-running v1.0.10 process held 309 AppKit
status item replica views and one Nano view. An isolated experiment removing and
recreating the item 33 times grew from 3 replica views at 15.3 MiB to 34 at 43.6 MiB.
Rapid redraws and hide/show cycles each stayed at one replica in separate runs.
A grouped reference tree showed AppKit notification blocks retaining replica views.
This reproduces a retention mechanism. It does not establish what caused all 309
views in the original process.

For a real sleep or display test, run attach mode in separate awake windows before
and after each change. Record screen count and uptime. Outside timed runs, inspect
`footprint -p PID` and `heap -s PID` for changes in image storage and replica counts.
These diagnostic class names can change with macOS. The shipped app uses public
AppKit APIs, keeps a single status item and never restarts itself to reset memory.
