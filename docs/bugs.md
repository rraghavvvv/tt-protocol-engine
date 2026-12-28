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

## 3. Test read combinational outputs before they settled (found 20 Dec 2026)
- **Symptom:** delay counter test failed although the hardware was correct.
- **Found by:** first run of test_delay_counter.py.
- **Cause:** the test set tick/delay and read execute/advance in the same instant, before the simulator updated them.
- **Fix:** wait 1 ns (`await Timer(1, unit="ns")`) after changing inputs, before reading combinational outputs.

## 4. Echo dropped bit 0 of every byte after the first (design limitation)
- **Seen:** echo test got b'H\xa4\x90' instead of b'HI!'; each wrong byte was shifted one bit right with the stop bit read as bit 7.
- **Cause:** one program does both RX and TX, so while it sends its stop bit it isn't watching rx. When the next start bit arrived early, WAIT caught it ~5 ticks late and every sample landed one bit late.
- **Fix now:** the test pauses 2 bit-times between bytes.
- **Real fix (planned):** separate RX/TX state machines with FIFOs, so the chip listens while it talks.

- **Real fix (done):** split the core into two state machines (receive + send) with RX/TX FIFOs and blocking PULL/PUSH. The echo test now sends "Hello, chip!" back to back with no pauses and every byte comes back.

## 5. Program memory test could not see a stuck write-enable (test escape)
- **Seen:** injected bug `if (1'b1)` (write on every clock) and the tests still PASSED.
- **Cause:** the test left waddr/wdata unchanged after each write, so the broken memory kept rewriting the same value into the same line: no visible damage.
- **Fix:** after every write, the test puts random junk on waddr/wdata with we = 0. The injected bug now fails both tests.
- **Lesson:** a mutation that survives means the TEST has a hole, not just the design.