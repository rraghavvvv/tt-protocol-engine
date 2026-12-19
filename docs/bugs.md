# Bug log
## 1. Clock divider off-by-one (found 18 Dec 2026)
- **Symptom:** with divisor N, ticks came every N+1 clocks.
- **Found by:** test_clk_div.py (N = 1 expected about 10 ticks, got 5).
- **Cause:** compared `count >= divisor` instead of `count >= divisor - 1`.
- **Fix:** compare against `divisor - 1`. Test passes.

## 2. Blink test could pass without any blinking (found 19 Dec 2026)
- **Symptom:** with SET broken, the LED never changed, but blink_pattern still passed.
- **Found by:** breaking the decoder on purpose (OP_SET = 111).
- **Cause:** the test only checked the runs it saw; with no blinking there were no runs to check.
- **Fix:** assert at least 6 complete runs. Lesson: a test must prove something actually happened.