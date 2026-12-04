"""scripts/ab_cpu.py on a small hand-built journal (run with `python -I tests/test_ab_cpu.py`)."""

import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "scripts"))
import ab_cpu  # noqa: E402

def line(number, bits, frame, busy, list_ms, draws=2000, p99=40.0, over=0):
    on = "SW" if bits & 1 else ""
    return (
        f"A/B phase {number} bits {bits} on [{on}]: 200 frames, mean {frame:.1f} ms, median 20.0, p90 30.0, "
        f"{draws} draws a frame; title presents jitter 1.0 ms spread 2.0; host presents 200 mean 20.0 ms "
        f"jitter 1.0 spread 2.0; card idle 5.0 ms a frame, busy {busy:.1f}; submitting thread worked 9.0; "
        f"tail: p99={p99:.1f}ms max={p99 + 5:.1f}ms over100={over}; "
        f"cpu: list_calls={list_ms:.3f}ms tables=40.00 search=0.500ms submit_user=3.000ms submit_kernel=0.400ms"
    )

class AbCpu(unittest.TestCase):
    def test_pairs_and_filter(self):
        log = [
            "noise",
            line(1, 0, 20.0, 10.0, 4.0, p99=40.0),
            line(2, 1, 18.0, 9.0, 3.0, p99=30.0),
            line(3, 0, 22.0, 11.0, 5.0, p99=60.0, over=1),
            line(4, 1, 20.0, 10.0, 4.0),
            line(5, 0, 50.0, 40.0, 9.0, draws=10),
        ]
        phases = ab_cpu.parse(log)
        self.assertEqual(sorted(phases), [1, 2, 3, 4])
        self.assertEqual(phases[2]["list_calls_ms"], 3.0)
        self.assertEqual(phases[2]["on"], ["SW"])
        text = ab_cpu.report(phases)
        self.assertIn("bit 0 (SW)", text)
        self.assertIn("frame_ms: median off 21.000 on 19.000; on-off paired -2.667", text)
        self.assertIn("list_calls_ms: median off 4.500 on 3.500; on-off paired -1.333", text)
        self.assertIn("(95 %, 3 pairs)", text)
        self.assertIn("p99_ms: median off 50.000 on 35.000", text)
        self.assertIn("phases with a frame over 100 ms: off 1/2 on 0/2", text)
        self.assertIn("worst frame: off 65.0 ms on 45.0 ms", text)
        self.assertIn("INSIDE the 95 % interval", text)
        self.assertIn("submit_kernel_ms: median off 0.400", text)

    def test_a_clear_gap_is_outside(self):
        log = []
        for n in range(1, 9):
            on = n % 2 == 0
            log.append(line(n, int(on), 10.0 if on else 20.0 + n % 3 * 0.1, 5.0, 3.0))
        text = ab_cpu.report(ab_cpu.parse(log))
        self.assertIn("frame_ms: median off 20.100 on 10.000; on-off paired", text)
        self.assertIn("OUTSIDE the 95 % interval", text)

    def test_interval(self):
        mean, half = ab_cpu.interval([1.0, 3.0])
        self.assertEqual(mean, 2.0)
        self.assertAlmostEqual(half, 12.706 * math.sqrt(2) / math.sqrt(2), places=3)
        self.assertIsNone(ab_cpu.interval([1.0])[1])

    def test_empty(self):
        self.assertIn("no phase in the world", ab_cpu.report({}))

import math  # noqa: E402

if __name__ == "__main__":
    unittest.main()
