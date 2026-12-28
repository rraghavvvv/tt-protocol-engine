import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge


async def start(dut, msb_first=0):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())  # 50 MHz
    dut.msb_first.value = msb_first
    dut.load.value = 0
    dut.shift.value = 0
    dut.load_data.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 2)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1


async def one_clock(dut, load=0, data=0, shift=0):
    """Set the inputs, let one rising edge happen, return the bit now at the exit."""
    dut.load.value = load
    dut.load_data.value = data
    dut.shift.value = shift
    await FallingEdge(dut.clk)
    return int(dut.out_bit.value)


@cocotb.test()
async def send_letter_A(dut):
    """Load 'A' (65 = 0100 0001) and read the bits out smallest-first."""
    await start(dut)
    first = await one_clock(dut, load=1, data=ord("A"))   # load the byte
    bits = [first]
    for _ in range(7):                                    # shift out the other 7
        bits.append(await one_clock(dut, shift=1))

    dut._log.info(f"'A' = {ord('A')} = {ord('A'):08b}; bits out, smallest first: {bits}")
    assert bits == [1, 0, 0, 0, 0, 0, 1, 0], f"wrong bit order: {bits}"

    assert await one_clock(dut, shift=1) == 0, "after 8 shifts the register should be empty (0)"
    assert await one_clock(dut) == 0, "with no load or shift, it must hold"
    dut._log.info("letter A came out correctly, bit 0 first")


@cocotb.test()
async def send_letter_A_msb_first(dut):
    """Same 'A', but biggest bit first (SPI / I2C order): 0100 0001 read from the left."""
    await start(dut, msb_first=1)
    first = await one_clock(dut, load=1, data=ord("A"))
    bits = [first]
    for _ in range(7):
        bits.append(await one_clock(dut, shift=1))
    dut._log.info(f"'A' biggest bit first: {bits}")
    assert bits == [0, 1, 0, 0, 0, 0, 0, 1], f"wrong bit order: {bits}"


@cocotb.test()
async def random_against_model(dut):
    """Random loads, shifts and directions; a Python model tracks the register."""
    await start(dut)
    random.seed(3)
    model = 0                                   # the model's copy of the 8 bits
    for clock_number in range(2000):
        load = random.random() < 0.15           # sometimes load a new byte
        shift = random.randint(0, 1)
        data = random.randint(0, 255)
        msb = random.randint(0, 1)              # the order setting can change at any time
        dut.msb_first.value = msb

        if load:                                # what the register SHOULD do
            model = data
        elif shift:
            model = (model << 1) & 0xFF if msb else model >> 1

        got = await one_clock(dut, int(load), data, shift)
        expected = (model >> 7) & 1 if msb else model & 1
        assert got == expected, (f"clock {clock_number}: load={int(load)} shift={shift} msb_first={msb} "
                                 f"-> expected out_bit {expected}, got {got}")
    dut._log.info("2000 random clocks: hardware matched the model every time")