import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())  # 50 MHz
    dut.shift.value = 0
    dut.in_bit.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 2)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1


async def one_clock(dut, shift=0, bit=0):
    """Set the inputs, let one rising edge happen, return the register's 8 bits."""
    dut.shift.value = shift
    dut.in_bit.value = bit
    await FallingEdge(dut.clk)
    return int(dut.isr.value)


@cocotb.test()
async def receive_letter_A(dut):
    """Feed in 'A' the way UART sends it (smallest bit first); the register must hold 65."""
    await start(dut)
    bits = [1, 0, 0, 0, 0, 0, 1, 0]          # 'A' = 0100 0001, smallest bit first
    for b in bits:
        got = await one_clock(dut, shift=1, bit=b)
    dut._log.info(f"fed in {bits}; register holds {got} = {got:08b} = {chr(got)!r}")
    assert got == ord("A"), f"expected 65 ('A'), got {got}"

    assert await one_clock(dut) == ord("A"), "with shift = 0, it must hold"
    dut._log.info("letter A was put back together correctly")


@cocotb.test()
async def random_against_model(dut):
    """Random shifts and bits; a Python model tracks the register."""
    await start(dut)
    random.seed(4)
    model = 0
    for clock_number in range(2000):
        shift = random.randint(0, 1)
        bit = random.randint(0, 1)

        if shift:                                    # what the register SHOULD do
            model = (bit << 7) | (model >> 1)        # new bit at the top, rest step right

        got = await one_clock(dut, shift, bit)
        assert got == model, (f"clock {clock_number}: shift={shift} bit={bit} "
                              f"-> expected {model:08b}, got {got:08b}")
    dut._log.info("2000 random clocks: hardware matched the model every time")