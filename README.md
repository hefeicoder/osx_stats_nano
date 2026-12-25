<img src="icon.png" width="128" alt="OSX Stats Nano icon">

# OSX Stats Nano

An ultra-lightweight macOS menu bar system monitor for CPU, RAM, GPU and network speed. Free and open source, built with Swift and AppKit.

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-blue)
![Swift 5.9](https://img.shields.io/badge/Swift-5.9-orange)
![License: MIT](https://img.shields.io/badge/License-MIT-green)
[![Download](https://img.shields.io/github/v/release/hefeicoder/osx_stats_nano?label=download&color=blue)](https://github.com/hefeicoder/osx_stats_nano/releases/latest)

[Website](https://hefeicoder.github.io/osx_stats_nano/) · [Install](#install) · [Layouts](#four-menu-bar-layouts) · [Compare apps](https://hefeicoder.github.io/osx_stats_nano/compare/stats/)

## How lightweight is Nano?

Medians of five 30-second runs per app on an Apple M1 Max. We ran one app at a time with its menu closed.

| App | CPU (% of one core) | Memory | CPU power |
| --- | ---: | ---: | ---: |
| **Nano 1.0.14** | **0.100%** | **11.6 MiB** | **0.512 mW** |
| AirStats 1.7 | 0.143% | 12.9 MiB | 0.707 mW |
| Stats 3.1.4 | 0.980% | 33.2 MiB | 7.983 mW |

Each app kept its own default readings and refresh rates. We grouped Stats’ five widgets so they all fit beside the notch. CPU power alone can’t predict battery life.

[Benchmark methodology](docs/benchmarks/nano-vs-airstats-vs-stats.md) · [Raw results](docs/benchmarks/nano-v1.0.14-airstats-v1.7-stats-v3.1.4.csv) · [Measure Nano on your Mac](docs/performance.md)

## Four menu bar layouts

The default **Compact rings** layout uses **44% less space** than **Classic**. Choose **Mini bars** to fit all four readings in 74 points, or **One icon** for a 24-point view with network speeds in the dropdown.

<img src="docs/screenshots/layouts.png" width="408" alt="Menu bar layouts at the same scale. Compact rings 106 pt, Mini bars 74 pt, One icon 24 pt and Classic 189 pt.">

Click Nano in the menu bar and choose **Layout**. Nano remembers your choice. [Try all four layouts in your browser](https://hefeicoder.github.io/osx_stats_nano/#layouts).

## Top processes on demand

Hover over **CPU**, **Memory**, **GPU**, **Down**, or **Up** to see up to five processes. Only the open submenu samples processes. It refreshes every two seconds.

- CPU shows percent of one core. Memory shows physical footprint.
- GPU ranks processes by GPU time where the driver reports it. These percentages can overlap and may differ from total GPU usage.
- Down and Up show external download and upload rates after about two seconds. Nano runs macOS’s `nettop` only while a network submenu is open.

## Install

Requires macOS 13 or later. Quit any running copy of Nano first.

### Homebrew (recommended)

[Homebrew](https://brew.sh/) builds Nano from source on your Mac and handles upgrades. Building locally usually avoids the first-launch warning macOS can show for the unnotarized app in the [DMG](#download-a-dmg).

You’ll need Swift 5.9 or later. To install the Xcode Command Line Tools, run `xcode-select --install`.

```bash
brew install hefeicoder/tap/osx-stats-nano
```

Run `osx-stats-nano` to launch Nano in the menu bar. It has no main window or Dock icon.

<details>
<summary>Upgrade or uninstall</summary>

Quit Nano first.

**Upgrade and relaunch**

```bash
brew update
brew upgrade hefeicoder/tap/osx-stats-nano
osx-stats-nano
```

**Uninstall** (keeps your settings)

```bash
brew uninstall hefeicoder/tap/osx-stats-nano
```

</details>

### Download a DMG

[Download the latest DMG](https://github.com/hefeicoder/osx_stats_nano/releases/latest), open it and drag **OSXStatsNano** into **Applications**.

The app isn’t notarized by Apple. If macOS blocks the first launch, review [Apple’s guidance](https://support.apple.com/en-us/102445) and proceed only if you trust the download.

## Project

[Build from source](https://hefeicoder.github.io/osx_stats_nano/install/#source) · [Report a bug](https://github.com/hefeicoder/osx_stats_nano/issues) · [Suggest a feature](https://github.com/hefeicoder/osx_stats_nano/discussions) · [MIT license](LICENSE)
