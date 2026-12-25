# Changelog

## [1.0.17] - 2026-12-25

- Hover over GPU, Down, or Up to see up to five processes ranked by GPU time, download speed, or upload speed. The list refreshes every two seconds while open. GPU details depend on driver support (#28).

## [1.0.16] - 2026-12-25

- The top five CPU and memory processes now refresh every two seconds while their submenu is open. Nano stops scanning processes as soon as you close it (#27).

## [1.0.15] - 2026-12-14

- Hover over CPU or Memory in Nano’s menu to see the top five processes. Nano takes a fresh snapshot only when the submenu opens (#26).

## [1.0.14] - 2026-12-13

- Choose Compact rings, Mini bars, One icon or Classic from Nano’s Layout menu. Changes take effect immediately and persist across launches (#21).
- Save 44% of the menu bar space used by Classic with the new Compact rings default (106 vs. 189 points with all metrics available). One icon uses 24 points and keeps network speeds in the dropdown (#21).

## [1.0.13] - 2026-12-13

- Install Nano with `brew install hefeicoder/tap/osx-stats-nano` (#18).
- Update the Homebrew tap after a successful release and verify the public install on macOS (#18).

## [1.0.12] - 2026-12-13

- Show the installed version in the menu and load the detail rows on first open (#15).
- Skip redundant menu bar updates when the displayed values stay the same (#15).
- Keep sampling while the screens sleep and show the latest values on wake (#15).
- Add repeated performance trials and process CPU power measurements on supported Macs (#15).

## [1.0.11] - 2026-12-13

- Install and upgrade Nano from the project's Homebrew tap (#12).
- Skip hidden metrics, preserve independent polling intervals, and reuse menu bar drawing resources (#13).
- Check menu bar functionality and resource budgets in CI, including simulated wake cycles (#13).

## [1.0.10] - 2026-04-06

### Fix: remove unnecessary StatusBarController recreation on wake

**Symptom observed (Apr 6 2026):**
After connecting an external monitor and rearranging displays, the system log showed
recurring `[BSBlockSentinel:FBSWorkspaceScenesClient] failed!` errors from the BaseBoard
framework. These appeared immediately after the display reconfiguration event and then
continued at ~10-minute intervals, suggesting the ControlCenter scene for the status bar
item was failing to reconnect after being torn down.

**Root cause analysis:**
`systemDidWake` was recreating the entire `StatusBarController` (and therefore a new
`NSStatusItem`) on every wake. The original justification (PR #2, Mar 28 2026) was that
"NSStatusItem can become invalid after a long overnight sleep". However:

1. On modern macOS, `NSStatusItem` is retained and managed by ControlCenter across
   sleep/wake cycles — it does not become invalid.
2. The actual post-sleep crash (PR #3, Apr 3 2026) was caused by `NetworkMonitor`'s stale
   `previousTime` causing a UInt64 overflow, and was already fixed by calling `reset()` in
   `StatsPoller.start()`.
3. Recreating `NSStatusItem` during an already-unstable window (display reconfiguration,
   system wake) tears down the active ControlCenter scene and requests a new one, which
   times out → `BSBlockSentinel` failures.

**Hypothesis:**
The `StatusBarController` recreation was never necessary and was masking the real fix
(monitor state reset). Removing it eliminates the scene churn and the `BSBlockSentinel`
errors. If the status bar item ever genuinely disappears after a long sleep in a future
macOS version, that would need a targeted investigation rather than a blanket recreation.

**Change:**
`systemDidWake` now only restarts the poller (which already calls `cpuMonitor.reset()` and
`networkMonitor.reset()` internally). No `StatusBarController` recreation. No display
change notification handler needed — ControlCenter repositions status items automatically
when display topology changes.

---

## [1.0.9] - 2026-04-03

- Fix: reset monitor state on wake to prevent post-sleep crash (NetworkMonitor UInt64 overflow)

## [1.0.8] - 2026-03-28

- Fix: cache arrow font as stored property to prevent nil crash during draw

## [1.0.7] and earlier

- See git log
