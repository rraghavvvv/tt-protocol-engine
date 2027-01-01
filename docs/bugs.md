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

## 6. Back-to-back SPI frames merged into one (host timing requirement)
- **Seen:** a STATUS frame followed straight away by READ_RX returned garbage; the second command byte was treated as data.
- **Cause:** the test's SPI controller kept cs_n high for only 1 ns between frames. The chip samples cs_n through a 2-flip-flop synchronizer at 20 ns per clock, so the gap was invisible and the two frames looked like one.
- **Fix:** cs_n must stay high for at least ~3 clocks (60 ns at 50 MHz) between frames. The tests use 500 ns, and this goes in the datasheet as a host timing requirement.

## 7. READ_RX could lose a byte that arrived mid-transfer (race condition)
- **Seen:** directed test: a byte pushed into the RX FIFO during a READ_RX dummy byte disappeared. The host got 0x00 and the FIFO was empty afterwards.
- **Cause:** the reply was chosen when the previous byte ended (FIFO empty → 0), but the pop decision looked at the FIFO again at the end of the dummy byte (now not empty) and removed the new byte, which had never been sent.
- **Fix:** snapshot the front byte and a "valid" flag one clock after each byte; send the snapshot; pop only if the snapshot was valid. What is removed now always matches what was sent.

## 8. The rx pin entered the chip without a synchronizer (found in design review)
- **Seen:** no test failure: simulation cannot show metastability. Found by reviewing every input path while adding the pin unit.
- **Cause:** the UART rx pin went straight into the state machine's WAIT/IN logic. On silicon, an rx edge landing on a clock edge could make WAIT and IN see different values.
- **Fix:** the pin unit puts a 2-flip-flop synchronizer on all 8 protocol pins. Lesson: some bugs are found by review, not by tests.

## 9. A switched-off state machine still ran its first instruction (found by the gate-level test)
- **Seen:** GitHub gl_test (run #26): `chip_loads_uart_and_sends` timed out, but only when it ran FIRST. All RTL tests passed, and the same UART code passed in the next gate-level test.
- **Cause:** a machine whose CTRL bit is 0 is held in reset, but its delay counter still produced `execute` on every tick, so the instruction at its start line kept running. At power-up that line is unwritten: in RTL the instruction is X and Icarus treats `if (X)` as false, so ~3,500 X PUSH/PULL pulses were silently ignored. Real gates store the X in the FIFO's flip-flops, which breaks the FIFO. On silicon, memory powers up random, so a switched-off machine sitting on a PULL would eat the host's TX bytes.
- **Fix:** the delay counter only gets ticks while the machine runs: `.tick(tick && rst_n && !stalled)`. New test `switched_off_machine_takes_nothing`: PULL at the start line, machine off, 4 bytes written → the TX FIFO must still be full (it was empty before the fix). Reproduced locally with IHP's cell models: before the fix the test failed at the same time as on GitHub (1174280 ns); after it, all gate-level tests pass.
- **Lesson:** RTL simulation can hide X problems. Gate-level simulation is not a formality.

## 10. A hand-encoded test program passed by accident (test bug, found by its own second case)
- **Seen:** `jmp_pin_wait_with_timeout`: the "device answers in time" case passed, but the "device answers too late" case reported 99 instead of 0 (timeout).
- **Cause:** line 42 was meant to be `JMP X--, 41` (`0x00A9`) but was typed as `0x0029` = `JMP 41`. X never counted down, so the "timeout" loop waited forever. The first case still passed, because waiting forever also catches a device that answers quickly.
- **Fix:** `0x00A9`; every word of the new programs checked against a small Python encoder; a 200 us pause so the late device has finished before the "no device" case.
- **Lesson:** a branch needs a test for BOTH outcomes. Hand-encoding machine code is error-prone: this is why the assembler (`tools/asm.py`) exists.