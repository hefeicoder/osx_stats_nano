<img src="icon.png" width="128">

# OSX Stats Nano

An ultra-lightweight macOS menu bar system monitor for CPU, RAM, GPU and network speed. Free and open source, built with Swift and AppKit.

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-blue)
![Swift 5.9](https://img.shields.io/badge/Swift-5.9-orange)
![License: MIT](https://img.shields.io/badge/License-MIT-green)
[![Download](https://img.shields.io/github/v/release/hefeicoder/osx_stats_nano?label=download&color=blue)](https://github.com/hefeicoder/osx_stats_nano/releases/latest)

[Website](https://hefeicoder.github.io/osx_stats_nano/) · [Install](#install) · [Nano vs. Stats](https://hefeicoder.github.io/osx_stats_nano/compare/stats/)

## How lightweight is Nano?

**79% less CPU · 60% less memory · 81% lower CPU power** than [Stats 3.1.4](https://github.com/exelban/stats/releases/tag/v3.1.4) on an Apple M1 Max with each app’s default settings.

Nano 1.0.12 used **0.41% of one CPU core** and **13.7 MiB** of memory (medians of five 60-second trials). The apps use different widgets and refresh rates.

[Benchmark methodology](docs/benchmarks/nano-vs-stats.md) · [Raw results](docs/benchmarks/nano-v1.0.12-stats-v3.1.4.csv)

## What it does

<img src="docs/screenshots/preview.png" alt="Nano menu bar with CPU, memory, GPU and transfer rates" width="37%">

- **CPU** — ring gauge (green)
- **Memory** — ring gauge (orange)
- **GPU** — ring gauge (purple, hidden if unavailable)
- **Network** — ↓/↑ throughput text

Click the menu bar item for a detailed breakdown with core counts and live-updating values.

## Feedback

- **Bug reports** → [GitHub Issues](https://github.com/hefeicoder/osx_stats_nano/issues)
- **Ideas & feature requests** → [GitHub Discussions](https://github.com/hefeicoder/osx_stats_nano/discussions)

## Why another stats app?

Nano keeps one menu bar item across sleep and wake. It skips hidden metrics, caches icons and text measurements, and requests redraws only when readings change enough to matter.

You can [measure Nano's resource use](docs/performance.md) on your own Mac. The integration test tracks memory growth, CPU time, wakeups and disk writes during normal polling, rapid redraws and simulated wakes. It can also sample running apps side by side.

## Install

### Homebrew (build from source)

You'll need macOS 13+, [Homebrew](https://brew.sh/) and Swift 5.9 or newer. If the Xcode Command Line Tools are missing, run `xcode-select --install` first.

Quit any running copy of Nano, then install it in Terminal.

```bash
brew install hefeicoder/tap/osx-stats-nano
```

Homebrew adds the [distribution tap](https://github.com/hefeicoder/homebrew-tap) automatically and builds Nano locally from this project's tagged source. Run `osx-stats-nano` to launch it. Homebrew keeps its copy separate from any version in `/Applications`.

<details>
<summary>Already installed from hefeicoder/nano?</summary>

You can keep your installation and run `brew upgrade hefeicoder/nano/osx-stats-nano` after quitting Nano. Both taps follow the same releases.

Homebrew can't install Nano from two taps at once. To switch to the new tap, quit Nano and run these commands.

```bash
brew uninstall hefeicoder/nano/osx-stats-nano
brew install hefeicoder/tap/osx-stats-nano
```

Run `osx-stats-nano` to relaunch with your existing settings. You can then remove the old tap with `brew untap hefeicoder/nano`.

</details>

**Upgrade** after quitting the app.

```bash
brew update
brew upgrade hefeicoder/tap/osx-stats-nano
osx-stats-nano
```

**Uninstall** after quitting the app. Your configuration file is preserved.

```bash
brew uninstall hefeicoder/tap/osx-stats-nano
```

If you no longer use this tap, run `brew untap hefeicoder/tap`.

### Download a DMG

1. Download `OSXStatsNano-x.x.x.dmg` from [Releases](https://github.com/hefeicoder/osx_stats_nano/releases/latest)
2. Open the DMG and drag **OSXStatsNano** into Applications
3. Open the app

> [!WARNING]
> **First launch:** macOS will block the app since it is not notarized. To open it:
> - Run in Terminal: `xattr -d com.apple.quarantine /Applications/OSXStatsNano.app`, or
> - Go to **System Settings → Privacy & Security**, scroll down to find _"OSXStatsNano was blocked"_, and click **Open Anyway**
>
> On macOS Ventura+, double-clicking shows a "Move to Trash / Done" dialog with no Open option — dismiss it with **Done**, then follow the Privacy & Security steps above.

### Build from a checkout

```bash
git clone https://github.com/hefeicoder/osx_stats_nano.git
cd osx_stats_nano
./run.sh
```

Requires macOS 13+ and Swift 5.9 or newer.

## Configuration

On first launch, a config file is created at `~/.config/osx-stats-nano/config.yaml`. Edit and restart the app to apply changes.

```yaml
# ── Polling intervals (seconds) ─────────────────
# Minimum: 0.5s (gpu minimum: 1.0s)
# GPU uses IOKit which is heavier — 6s recommended.

cpu_interval: 2.0      # default: 2.0
memory_interval: 2.0   # default: 2.0
gpu_interval: 6.0      # default: 6.0
network_interval: 2.0  # default: 2.0

# ── Visibility ───────────────────────────────────
# Options: true | false

show_cpu: true         # default: true
show_memory: true      # default: true
show_gpu: true         # default: true
show_network: true     # default: true

# ── Widget style ─────────────────────────────────
# Options: circle | bar | vbar

cpu_style: circle      # default: circle
memory_style: circle   # default: circle
gpu_style: circle      # default: circle

# ── Widget color ─────────────────────────────────
# Options: green | orange | blue | red | purple | yellow | pink | teal

cpu_color: green       # default: green
memory_color: orange   # default: orange
gpu_color: purple      # default: purple

# ── Icons (SF Symbol names) ──────────────────────
# Browse at: developer.apple.com/sf-symbols
# cpu:     cpu | cpu.fill | bolt | bolt.fill
# memory:  memorychip | memorychip.fill
# gpu:     display | display.fill | rectangle.3.group
# network: network | wifi | antenna.radiowaves.left.and.right

cpu_icon: cpu
memory_icon: memorychip
gpu_icon: display
network_icon: network
```

## Architecture

```
Monitors (system calls)  →  StatsPoller (background timer)  →  StatsSnapshot (cache)  →  Display (widgets)
```

| Layer | What it does |
|-------|-------------|
| **Monitors** | Thin wrappers around Mach (`host_processor_info`, `host_statistics64`), BSD (`getifaddrs`), and IOKit (`IOAccelerator`) |
| **StatsPoller** | Single `DispatchSourceTimer` on a utility queue; each monitor fires on its own interval |
| **StatsSnapshot** | Immutable value type with `isDifferent()` — 1% threshold for CPU/Mem/GPU, 1 KB/s for network |
| **StatusBarView** | Custom `NSView` on the `NSStatusItem` button that reuses widget storage and caches layout width |
| **StatsMenuBuilder** | Reuses AppKit menu items and refreshes their values while the menu is open |

## Project Structure

```
Sources/
├── main.swift                    # Entry point
├── AppDelegate.swift             # Lifecycle, wires poller → display
├── AppConfig.swift               # YAML config loader (no dependencies)
├── StatsPoller.swift             # Background polling with per-monitor intervals
├── StatsSnapshot.swift           # Immutable cache with change detection
├── StatusBarController.swift     # NSStatusItem + custom NSView
├── Monitors/
│   ├── CPUMonitor.swift          # Mach host_processor_info
│   ├── MemoryMonitor.swift       # Mach host_statistics64
│   ├── GPUMonitor.swift          # IOKit IOAccelerator
│   └── NetworkMonitor.swift      # BSD getifaddrs
├── Widgets/
│   ├── StatusBarWidget.swift        # Protocol
│   ├── PercentageBarWidget.swift    # Horizontal bar
│   ├── PercentageCircleWidget.swift # Ring gauge
│   ├── VerticalBarWidget.swift      # Vertical bar
│   ├── NetworkWidget.swift          # Stacked ↓/↑ network
│   └── TextWidget.swift             # Plain text
└── Views/
    └── StatsDetailView.swift     # Dropdown detail panel
```

## Releasing Nano

To release, bump [VERSION](VERSION) in a PR (for example, from `1.0.11` to `1.0.12`) and merge it into `main`. Use three numbers without a `v` prefix. Leave the Homebrew formula unchanged. To preview the installer locally, run `./package.sh` on a Mac.

[Release Nano](.github/workflows/release.yml) runs when a push to `main` changes `VERSION`. It reruns functional tests and resource budgets, then tags the tested commit. It calculates the GitHub source archive's SHA-256 and builds and tests the updated formula on a fresh Mac. After those checks pass, it publishes the verified DMG with generated release notes and commits the formula to `main` using the repository token.

If a step fails, check [the workflow run](https://github.com/hefeicoder/osx_stats_nano/actions/workflows/release.yml) and rerun failed jobs after resolving the issue. The workflow can reuse a tag on the same commit and a published release with the expected DMG. Inspect any incomplete draft before retrying. Never move a published tag.

The [distribution tap](https://github.com/hefeicoder/homebrew-tap) checks for a new release every four hours. It verifies the tag, checksum and [formula](Formula/osx-stats-nano.rb) before copying the formula and testing the public install command on macOS. To publish sooner, run [Publish and test Nano](https://github.com/hefeicoder/homebrew-tap/actions/workflows/nano.yml) manually after Release Nano succeeds.

## License

MIT — see [LICENSE](LICENSE).
