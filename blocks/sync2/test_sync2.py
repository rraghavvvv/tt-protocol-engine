import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())  # 50 MHz
    dut.d.value = 0xFF
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 2)
    await FallingEdge(dut.clk)
    assert int(dut.q.value) == 0xFF, "after reset every pin must read 1 (idle high)"
    dut.rst_n.value = 1


async def one_clock(dut, d):
    """Set the pins, let one rising edge happen, return what the inside of the chip sees."""
    dut.d.value = d
    await FallingEdge(dut.clk)
    return int(dut.q.value)


@cocotb.test()
async def arrives_two_clocks_late(dut):
    """Change the pins once; the output must change exactly 2 clocks later, not 1, not 3."""
    await start(dut)
    seen = [await one_clock(dut, 0x5A) for _ in range(4)]   # pins change to 0x5A and stay
    dut._log.info(f"pins went 0xFF -> 0x5A; inside saw {[hex(v) for v in seen]}")
    assert seen == [0xFF, 0x5A, 0x5A, 0x5A], f"expected the change on the 2nd clock, got {seen}"
    dut._log.info("the change arrived exactly 2 clocks late")


@cocotb.test()
async def random_against_model(dut):
    """2000 clocks of random pins; the output must always be the input from 2 clocks before."""
    await start(dut)
    random.seed(6)
    history = [0xFF, 0xFF]                       # the model: what went in, 2 clocks ago and 1 ago
    for clock_number in range(2000):
        d = random.randint(0, 255)
        got = await one_clock(dut, d)
        history.append(d)
        expected = history[-2]                   # the value that went in one clock before this one
        assert got == expected, f"clock {clock_number}: expected {expected:#04x}, got {got:#04x}"
    dut._log.info("2000 random clocks: output was always the input from 2 clocks earlier")