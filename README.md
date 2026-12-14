<img src="icon.png" width="128" alt="OSX Stats Nano icon">

# OSX Stats Nano

An ultra-lightweight macOS menu bar system monitor for CPU, RAM, GPU and network speed. Free and open source, built with Swift and AppKit.

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-blue)
![Swift 5.9](https://img.shields.io/badge/Swift-5.9-orange)
![License: MIT](https://img.shields.io/badge/License-MIT-green)
[![Download](https://img.shields.io/github/v/release/hefeicoder/osx_stats_nano?label=download&color=blue)](https://github.com/hefeicoder/osx_stats_nano/releases/latest)

[Website](https://hefeicoder.github.io/osx_stats_nano/) · [Install](#install) · [Layouts](#four-menu-bar-layouts) · [Nano vs. Stats](https://hefeicoder.github.io/osx_stats_nano/compare/stats/)

## How lightweight is Nano?

**79% less CPU · 60% less memory · 81% lower CPU power** than [Stats 3.1.4](https://github.com/exelban/stats/releases/tag/v3.1.4) on an Apple M1 Max.

Nano 1.0.12 used **0.41% of one CPU core** and **13.7 MiB** of memory (medians of five 60-second trials). Both menus stayed closed. The apps used different default widgets and refresh rates.

[Benchmark methodology](docs/benchmarks/nano-vs-stats.md) · [Raw results](docs/benchmarks/nano-v1.0.12-stats-v3.1.4.csv) · [Measure Nano on your Mac](docs/performance.md)

## Four menu bar layouts

The default **Compact rings** layout uses **44% less space** than **Classic**. Choose **Mini bars** to fit all four readings in 74 points, or **One icon** for a 24-point view with network speeds in the dropdown.

<img src="docs/screenshots/layouts.png" width="408" alt="Menu bar layouts at the same scale. Compact rings 106 pt, Mini bars 74 pt, One icon 24 pt and Classic 189 pt.">

Click Nano in the menu bar and choose **Layout**. Nano remembers your choice. [Try all four layouts in your browser](https://hefeicoder.github.io/osx_stats_nano/#layouts).

## Install

Requires macOS 13 or later. Quit any running copy of Nano first.

### Homebrew

[Homebrew](https://brew.sh/) builds Nano from source with Swift 5.9 or later. If you need the Xcode Command Line Tools, run `xcode-select --install`.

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
