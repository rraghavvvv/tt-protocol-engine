# Bug log
## 1. Clock divider off-by-one (found 18 Dec 2026)
- **Symptom:** with divisor N, ticks came every N+1 clocks.
- **Found by:** test_clk_div.py (N = 1 expected about 10 ticks, got 5).
- **Cause:** compared `count >= divisor` instead of `count >= divisor - 1`.
- **Fix:** compare against `divisor - 1`. Test passes.