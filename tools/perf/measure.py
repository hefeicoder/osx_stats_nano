#!/usr/bin/env python3
"""Build and sample Nano or compare running macOS processes. See docs/performance.md."""
import argparse
import ctypes
import datetime
import json
import math
import os
import platform
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
FIELDS = ("start", "footprint_mib", "rss_mib", "lifetime_peak_mib", "cpu_seconds",
          "interrupt_wakeups", "idle_wakeups", "disk_write_bytes", "cpu_energy_nj")
SCENARIOS = ("normal", "redraw", "wake")


def run(*cmd):
    subprocess.run(cmd, check=True, stdout=sys.stderr)


def reader(tmp):
    lib = tmp / "usage.dylib"
    run("xcrun", "clang", "-O2", "-dynamiclib", HERE / "usage.c", "-o", lib)
    usage = ctypes.CDLL(str(lib)).usage
    usage.argtypes = [ctypes.c_int, ctypes.POINTER(ctypes.c_double)]
    usage.restype = ctypes.c_int

    def read(pid):
        values = (ctypes.c_double * len(FIELDS))()
        error = usage(pid, values)
        if error:
            raise RuntimeError(f"cannot sample PID {pid}: {os.strerror(error)}")
        return dict(zip(FIELDS, values))
    return read


def build(root, target):
    sources = sorted((root / "Sources").rglob("*.swift"))
    run("xcrun", "swiftc", "-O", "-whole-module-optimization", "-D", "RESOURCE_TEST",
        "-module-name", "OSXStatsNano", *sources, HERE / "Probe.swift", "-o", target)


def measure(read, groups, seconds, heartbeat=None, *, starts=None):
    """Use the same monotonic window for all targets. Never signal an attached PID."""
    if starts is None:
        starts = {}
    initial_energy = {}
    samples = {key: [] for key in groups}
    begin = time.monotonic()
    for i in range(seconds + 1):
        time.sleep(max(0, begin + i - time.monotonic()))
        now = time.monotonic() - begin
        if now - i > 0.8:
            raise RuntimeError("sampling delayed, retry on an awake, less busy Mac")
        if heartbeat:
            heartbeat()
        for name, pids in groups.items():
            missing_energy = False
            totals = dict.fromkeys(FIELDS[1:], 0.0)
            for pid in pids:
                row = read(pid)
                start = row.pop("start")
                if starts.setdefault(pid, start) != start:
                    raise RuntimeError(f"PID {pid} changed during measurement")
                for key in totals:
                    totals[key] += row[key]
                energy = row["cpu_energy_nj"]
                first = initial_energy.setdefault(pid, energy)
                if not energy or (i > 0 and i == seconds and energy <= first):
                    # Invalidate this window if any member lacks a usable counter.
                    missing_energy = True
            if missing_energy:
                totals["cpu_energy_nj"] = None
            samples[name].append(dict(seconds=now, **totals))
    return samples


def summarize(rows):
    dt = rows[-1]["seconds"] - rows[0]["seconds"]
    def rate(key):
        delta = rows[-1][key] - rows[0][key]
        if delta < 0:
            raise ValueError(f"counter reset: {key}")
        return delta / dt

    energy = [r.get("cpu_energy_nj") for r in rows]
    # Missing, flat or reset counters cannot support a power estimate.
    power = None
    if all(energy) and energy[-1] > energy[0] and all(a <= b for a, b in zip(energy, energy[1:])):
        power = rate("cpu_energy_nj") / 1e6
    mem = [r["footprint_mib"] for r in rows]
    width = max(1, len(rows) // 4)
    growth = statistics.median(mem[-width:]) - statistics.median(mem[:width])
    return {
        "footprint_mib": statistics.median(mem),
        "peak_mib": max(mem),
        "growth_mib": growth,
        "rss_mib": statistics.median(r["rss_mib"] for r in rows),
        "cpu_percent": 100 * rate("cpu_seconds"),
        "cpu_power_mw": power,
        "interrupt_wakeups_s": rate("interrupt_wakeups"),
        "idle_wakeups_s": rate("idle_wakeups"),
        "disk_write_kib_s": rate("disk_write_bytes") / 1024,
    }


def failures(metrics, limits, base=None):
    errors = []
    for key, limit in limits.items():
        actual = metrics[key]
        maximum = limit["max"]
        if base is not None:
            maximum = min(maximum, base[key] + limit["delta"])
        if not math.isfinite(actual) or actual > maximum:
            errors.append(f"{key}: {actual:.4f} exceeds {maximum:.4f}")
    return errors


def progress(proc, previous):
    # The redraw probe also reports between polls. Drain throughout long runs.
    data = proc.stdout.read()
    if proc.poll() is not None:
        raise RuntimeError(f"Nano exited with {proc.returncode}")
    if data:
        previous = list(map(int, data.splitlines()[-1].split()))
    return previous


def check_redraw(initial, counts, duration):
    draws = counts[1] - initial[1]
    updates = counts[4] - initial[4]
    detail = (f"{updates} updates, {draws} draws in {duration}s "
              f"({updates/duration:.1f} updates/s, {draws/duration:.1f} draws/s)")
    print(f"Redraw workload: {detail}", file=sys.stderr, flush=True)
    if updates < duration * 24:
        raise RuntimeError(f"insufficient synthetic updates: {detail}")
    if draws < duration * 15:
        raise RuntimeError(f"insufficient redraws: {detail}")
    return {"updates": updates, "draws": draws}


def exercise(binary, scenario, read, warmup, duration):
    with subprocess.Popen([binary, "--" + scenario], stdout=subprocess.PIPE, bufsize=0) as proc:
        try:
            os.set_blocking(proc.stdout.fileno(), False)
            counts = [0, 0, 0, 0, 0]
            for _ in range(warmup):
                time.sleep(1)
                counts = progress(proc, counts)
            initial = counts
            last_tick = time.monotonic()

            def heartbeat():
                nonlocal counts, last_tick
                current = progress(proc, counts)
                if current[0] != counts[0]:
                    last_tick = time.monotonic()
                if time.monotonic() - last_tick > 6:
                    raise RuntimeError("missing live poll or main thread heartbeat for 6 seconds")
                counts = current

            parts = measure(read, {"nano": [proc.pid]}, duration, heartbeat)["nano"]
            ticks, draws, creations, wakes, _ = counts
            if ticks - initial[0] < duration * 0.35 or draws < 1:
                raise RuntimeError(f"poller or status item inactive: {counts}")
            workload = check_redraw(initial, counts, duration) if scenario == "redraw" else None
            if scenario == "wake" and wakes - initial[3] < duration * 0.75:
                raise RuntimeError(f"insufficient simulated wakes: {counts}")
            if creations != 1:
                raise RuntimeError(f"created {creations} status items, expected one")
            metrics = summarize(parts)
            metrics["lifetime_peak_mib"] = parts[-1]["lifetime_peak_mib"]
            return {"metrics": metrics, "samples": parts, "polls": ticks, "draws": draws,
                    "status_items": creations, "simulated_wakes": wakes, "redraw_window": workload}
        finally:
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()


def parse_targets(targets):
    groups = {}
    for spec in targets:
        name, sep, raw = spec.partition("=")
        if not sep or not name or name in groups:
            raise ValueError("expected unique NAME=PID[,PID...]")
        ids = [int(pid) for pid in raw.split(",")]
        if min(ids) < 1 or len(set(ids)) != len(ids):
            raise ValueError("PIDs must be distinct and positive")
        groups[name] = ids
    return groups


def aggregate(trials):
    """Preserve the single-run format and retain every sample for repeated runs."""
    if len(trials) == 1:
        return trials[0]
    metrics = {}
    for key in trials[0]["metrics"]:
        values = [trial["metrics"][key] for trial in trials]
        metrics[key] = statistics.median(values) if None not in values else None
    return {"metrics": metrics, "trials": trials}


def compare(result, prior, limits):
    metrics = result["metrics"]
    if prior is not None:
        result["delta"] = {k: v - prior[k] for k, v in metrics.items()
                           if v is not None and prior.get(k) is not None}
    errors = failures(metrics, limits, prior)
    # An absolute violation must never disappear into a median.
    for i, trial in enumerate(result.get("trials", []), 1):
        errors.extend(f"trial {i}: {msg}" for msg in failures(trial["metrics"], limits))
    return errors


def run_trials(binaries, scenario, read, args):
    runs = {key: [] for key in binaries}
    for index in range(args.trials):
        # Reverse every other pair to reduce run-order bias.
        order = reversed(binaries) if index % 2 else binaries
        for key in order:
            print(f"Measuring {scenario} {key} {index+1}/{args.trials}...", file=sys.stderr, flush=True)
            runs[key].append(exercise(binaries[key], scenario, read, args.warmup, args.duration))
    result = aggregate(runs["candidate"])
    if "reference" in runs:
        result["reference"] = aggregate(runs["reference"])
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--scenario", choices=(*SCENARIOS, "all"), default="all")
    mode.add_argument("--attach", action="append", metavar="NAME=PID[,PID...]")
    parser.add_argument("--duration", type=int, default=60, help="seconds per scenario")
    parser.add_argument("--warmup", type=int, default=10)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--trials", type=int, default=1, help="independent trials per scenario")
    comparison = parser.add_mutually_exclusive_group()
    comparison.add_argument("--compare-source", type=Path, help="alternate with this reference checkout")
    comparison.add_argument("--baseline", type=Path, help="matched Nano JSON report")
    parser.add_argument("--source", type=Path, default=ROOT, help="instrumented Nano source checkout")
    parser.add_argument("--label", default="", help="app versions, configuration and workload")
    args = parser.parse_args()
    if args.duration < 10 or args.warmup < 4:
        parser.error("duration must be at least 10 seconds and warmup at least 4")
    if args.trials < 1:
        parser.error("--trials must be positive")
    if args.attach and (args.baseline or args.compare_source or args.source != ROOT):
        parser.error("attach mode is read-only and does not gate third-party processes")
    if args.baseline and args.baseline.resolve() == args.out.resolve():
        parser.error("choose an output separate from the baseline")
    machine = dict(os=platform.mac_ver()[0], arch=platform.machine(),
                   chip=subprocess.check_output(["sysctl", "-n", "machdep.cpu.brand_string"], text=True).strip())
    protocol = dict(schema=1, machine=machine, warmup=args.warmup, duration=args.duration)
    if args.trials > 1:
        protocol["trials"] = args.trials
    report = dict(protocol=protocol, label=args.label, results={}, failures=[],
                  utc=datetime.datetime.now(datetime.timezone.utc).isoformat())
    base = json.loads(args.baseline.read_text()) if args.baseline else None
    if base is not None and (base["protocol"] != protocol or base["mode"] != "nano"):
        parser.error("baseline protocol or machine does not match")
    scenarios = SCENARIOS if args.scenario == "all" else [args.scenario]
    if base and not set(scenarios).issubset(base["results"]):
        parser.error("baseline is missing a requested scenario")
    with tempfile.TemporaryDirectory() as path:
        tmp = Path(path)
        read = reader(tmp)
        if args.attach:
            report["mode"] = "attach"
            targets = parse_targets(args.attach)
            starts = {}
            trials = {key: [] for key in targets}
            for _ in range(args.trials):
                time.sleep(args.warmup)
                for key, rows in measure(read, targets, args.duration, starts=starts).items():
                    trials[key].append(dict(metrics=summarize(rows), samples=rows))
            for key in targets:
                report["results"][key] = dict(aggregate(trials[key]), pids=targets[key])
        else:
            report["mode"] = "nano"
            binaries = {}
            if args.compare_source:
                binaries["reference"] = tmp / "NanoReference"
                build(args.compare_source, binaries["reference"])
            binaries["candidate"] = tmp / "NanoPerf"
            build(args.source, binaries["candidate"])
            budgets = json.loads((HERE / "budgets.json").read_text())
            for name in scenarios:
                result = run_trials(binaries, name, read, args)
                report["results"][name] = result
                prior = base["results"][name] if base else result.get("reference")
                errors = compare(result, prior["metrics"] if prior else None,
                                 {**budgets["common"], **budgets[name]})
                report["failures"].extend(f"{name}: {msg}" for msg in errors)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(report, indent=2, allow_nan=False) + "\n")
    print(json.dumps({"metrics": {n: r["metrics"] for n, r in report["results"].items()},
                      "delta": {n: r["delta"] for n, r in report["results"].items() if "delta" in r},
                      "failures": report["failures"]}, indent=2))
    return int(bool(report["failures"]))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError, RuntimeError, subprocess.CalledProcessError) as exc:
        print(f"measurement failed: {exc}", file=sys.stderr)
        sys.exit(2)
