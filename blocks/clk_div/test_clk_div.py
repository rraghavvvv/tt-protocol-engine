import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge


async def reset_with(dut, divisor):
    dut.divisor.value = divisor
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 3)
    await FallingEdge(dut.clk)
    assert dut.tick.value == 0, "tick must be 0 during reset"
    dut.rst_n.value = 1


@cocotb.test()
async def tick_every_n_clocks(dut):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())  # 50 MHz, like the real chip

    for n in [1, 2, 5, 54]:
        await reset_with(dut, n)

        tick_times = []                  # which clock numbers had tick = 1
        for clock_number in range(10 * n):
            await FallingEdge(dut.clk)   # look in the middle of each clock
            if dut.tick.value == 1:
                tick_times.append(clock_number)

        gaps = [b - a for a, b in zip(tick_times, tick_times[1:])]
        dut._log.info(f"N = {n}: ticks at {tick_times[:4]}..., gaps {set(gaps)}")
        assert len(tick_times) >= 9, f"N = {n}: expected about 10 ticks, got {len(tick_times)}"
        assert all(g == n for g in gaps), f"N = {n}: gaps should all be {n}, got {gaps}"