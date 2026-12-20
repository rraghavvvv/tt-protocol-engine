import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, Timer


async def reset(dut):
    dut.tick.value = 0
    dut.delay.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 2)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1


async def drive_and_read(dut, tick, delay):
    """Set the inputs, wait 1 ns for the logic to settle, then read the outputs."""
    dut.tick.value = tick
    dut.delay.value = delay
    await Timer(1, unit="ns")          # combinational outputs need a moment to update
    return int(dut.execute.value), int(dut.advance.value)


@cocotb.test()
async def each_delay_lasts_delay_plus_one_ticks(dut):
    """Tick every clock. For each delay 0..7, advance must come every delay + 1 ticks."""
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())  # 50 MHz
    for delay in range(8):
        await reset(dut)
        advance_at, execute_at = [], []
        for clock_number in range(8 * (delay + 1)):
            execute, advance = await drive_and_read(dut, tick=1, delay=delay)
            if execute:
                execute_at.append(clock_number)
            if advance:
                advance_at.append(clock_number)
            await FallingEdge(dut.clk)     # the rising edge in between updates the counter

        gaps = {b - a for a, b in zip(advance_at, advance_at[1:])}
        dut._log.info(f"delay {delay}: execute at {execute_at[:3]}..., advance at {advance_at[:3]}..., gap {gaps}")
        assert len(advance_at) >= 7, f"delay {delay}: hardly advanced: {advance_at}"
        assert gaps == {delay + 1}, f"delay {delay}: gaps {gaps}, expected {delay + 1}"
        assert execute_at[0] == 0, "the first tick must execute"
        assert [a + 1 for a in advance_at[:-1]] == execute_at[1:len(advance_at)], \
            "each new instruction must execute right after the previous one advanced"


@cocotb.test()
async def random_ticks_against_model(dut):
    """Random ticks and random delays; a Python model predicts execute and advance."""
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())
    await reset(dut)
    random.seed(2)
    left, delay = 0, 0                                  # the model's copy of the counter
    for clock_number in range(2000):
        if left == 0:                                   # fresh instruction: pick a new delay
            delay = random.randint(0, 7)
        tick = random.randint(0, 1)

        first = left == 0                               # what the hardware SHOULD output
        expected = (int(tick and first), int(tick and ((delay == 0) if first else left == 1)))
        got = await drive_and_read(dut, tick, delay)    # what the hardware DID output
        assert got == expected, (f"clock {clock_number}: tick={tick} delay={delay} left={left} "
                                 f"-> expected (execute, advance) {expected}, got {got}")

        if tick:                                        # what the register does at the edge
            left = delay if first else left - 1
        await FallingEdge(dut.clk)

    dut._log.info("2000 random clocks: hardware matched the model every time")
    