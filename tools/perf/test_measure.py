import unittest
from types import SimpleNamespace
from unittest.mock import patch

from measure import (FIELDS, aggregate, check_redraw, compare, failures, measure,
                     parse_targets, run_trials, summarize)


def row(t, memory):
    return dict(seconds=t, footprint_mib=memory, rss_mib=9, cpu_seconds=t/1000,
                interrupt_wakeups=3*t, idle_wakeups=t, disk_write_bytes=t*2048)


class MetricsTests(unittest.TestCase):
    def test_redraw_excludes_warmup_and_checks_input_and_rendering_separately(self):
        initial = [5, 150, 1, 0, 300]
        self.assertEqual(check_redraw(initial, [20, 600, 1, 0, 1200], 30),
                         {"updates": 900, "draws": 450})
        with self.assertRaisesRegex(RuntimeError, "insufficient redraws.*435 draws"):
            check_redraw(initial, [21, 585, 1, 0, 1200], 30)
        with self.assertRaisesRegex(RuntimeError, "insufficient synthetic updates"):
            check_redraw(initial, [20, 850, 1, 0, 900], 30)

    def test_time_normalization_and_growth_resist_one_spike(self):
        rows = [row(2*i, v) for i, v in enumerate([11, 10, 10, 12, 11, 11, 11, 11, 11, 12, 90, 12])]
        summary = summarize(rows)
        self.assertEqual(summary["footprint_mib"], 11)
        self.assertEqual(summary["peak_mib"], 90)
        self.assertEqual(summary["growth_mib"], 2)
        self.assertAlmostEqual(summary["cpu_percent"], 0.1)
        self.assertEqual(summary["interrupt_wakeups_s"], 3)
        self.assertEqual(summary["disk_write_kib_s"], 2)

    def test_cpu_energy_uses_elapsed_seconds_and_rejects_bad_counters(self):
        def power(values):
            return summarize([dict(row(t * 2, 10), cpu_energy_nj=v)
                              for t, v in enumerate(values)])["cpu_power_mw"]
        self.assertAlmostEqual(power([1_000_000, 6_000_000, 11_000_000]), 2.5)
        for values in ([0, 0], [None, 34], [9, 9], [10, 2, 11]):
            self.assertIsNone(power(values))

    def test_missing_energy_on_one_helper_invalidates_group_energy_only(self):
        def read(pid):
            return dict(dict.fromkeys(FIELDS, pid), cpu_energy_nj=pid - 1)
        sample = measure(read, {"app": [1, 2]}, 0)["app"][0]
        self.assertIsNone(sample["cpu_energy_nj"])
        self.assertEqual(sample["footprint_mib"], 3)

    def test_attach_rejects_pid_reuse_across_windows(self):
        starts = {}
        measure(lambda _: dict.fromkeys(FIELDS, 1), {"app": [7]}, 0, starts=starts)
        with self.assertRaisesRegex(RuntimeError, "PID 7 changed"):
            measure(lambda _: dict.fromkeys(FIELDS, 2), {"app": [7]}, 0, starts=starts)

    def test_medians_preserve_samples_and_fail_individual_absolute_breaches(self):
        trials = [{"metrics": {"cpu_percent": cpu, "cpu_power_mw": power}, "samples": [i]}
                  for i, (cpu, power) in enumerate([(0.4, 1), (1.2, None), (0.3, 3)])]
        result = aggregate(trials)
        self.assertEqual(result["metrics"], {"cpu_percent": 0.4, "cpu_power_mw": None})
        self.assertEqual(result["trials"][1]["samples"], [1])
        limits = {"cpu_percent": {"max": 1, "delta": 0.15}}
        errors = compare(result, {"cpu_percent": 0.2}, limits)
        self.assertAlmostEqual(result["delta"]["cpu_percent"], 0.2)
        self.assertNotIn("cpu_power_mw", result["delta"])
        self.assertEqual(len(errors), 2)
        self.assertIn("trial 2", errors[1])

    @patch("measure.exercise")
    def test_paired_trials_alternate_and_retain_both_builds(self, exercise):
        exercise.side_effect = [{"metrics": {"cpu_percent": x}} for x in (1, 2, 3, 4, 5, 6)]
        args = SimpleNamespace(trials=3, warmup=10, duration=30)
        result = run_trials({"reference": "A", "candidate": "B"}, "normal", None, args)
        self.assertEqual([c.args[0] for c in exercise.call_args_list], list("ABBAAB"))
        self.assertEqual(result["reference"]["metrics"]["cpu_percent"], 4)
        self.assertEqual(result["metrics"]["cpu_percent"], 3)

    def test_single_trial_works_with_a_saved_baseline_without_energy(self):
        trial = {"metrics": {"cpu_percent": 0.3, "cpu_power_mw": 2.2}, "samples": [0]}
        result = aggregate([trial])
        self.assertIs(result, trial)
        self.assertFalse(compare(result, {"cpu_percent": 0.1}, {}))
        self.assertNotIn("cpu_power_mw", result["delta"])

    def test_reset_is_invalid(self):
        with self.assertRaises(ValueError):
            summarize([row(0, 11), dict(row(1, 11), cpu_seconds=-1)])

    def test_absolute_and_relative_limits_both_apply(self):
        limits = {"cpu_percent": {"max": 0.5, "delta": 0.1}}
        self.assertFalse(failures(dict(cpu_percent=0.5), limits))
        self.assertTrue(failures(dict(cpu_percent=0.51), limits, dict(cpu_percent=0.49)))
        self.assertTrue(failures(dict(cpu_percent=0.3), limits, dict(cpu_percent=0.1)))
        self.assertTrue(failures(dict(cpu_percent=float("nan")), limits))
        with self.assertRaises(KeyError):
            failures({}, limits)

    def test_comparison_groups_sum_existing_pids(self):
        targets = parse_targets(["A=10,11", "B=12"])
        samples = measure(lambda pid: dict.fromkeys(FIELDS, pid), targets, 0)
        self.assertEqual(samples["A"][0]["footprint_mib"], 21)
        self.assertEqual(samples["B"][0]["footprint_mib"], 12)
        for bad in [["A=1,1"], ["A=1", "A=2"], ["A=0"]]:
            with self.assertRaises(ValueError):
                parse_targets(bad)
