import unittest

from measure import FIELDS, check_redraw, failures, measure, parse_targets, summarize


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
