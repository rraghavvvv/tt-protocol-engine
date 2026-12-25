import random
from collections import deque

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())  # 50 MHz
    dut.write.value = 0
    dut.write_data.value = 0
    dut.read.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 2)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1


async def one_clock(dut, write=0, data=0, read=0):
    """Set the inputs, let one rising edge happen, then wait for things to settle."""
    dut.write.value = write
    dut.write_data.value = data
    dut.read.value = read
    await FallingEdge(dut.clk)


@cocotb.test()
async def fill_and_empty(dut):
    """Write A B C D, try a 5th (must be ignored), then read them back in order."""
    await start(dut)
    assert dut.empty.value == 1 and dut.full.value == 0, "after reset: empty, not full"

    for letter in b"ABCD":
        await one_clock(dut, write=1, data=letter)
    assert dut.full.value == 1, "4 bytes in: must be full"

    await one_clock(dut, write=1, data=ord("E"))   # no room: must be ignored
    dut._log.info("wrote A B C D, then tried E while full")

    out = b""
    while dut.empty.value == 0:
        out += bytes([int(dut.read_data.value)])    # look at the front byte...
        await one_clock(dut, read=1)                # ...then take it
    dut._log.info(f"read back {out!r}")
    assert out == b"ABCD", f"expected b'ABCD' (E dropped), got {out!r}"

    await one_clock(dut, read=1)                    # reading an empty FIFO: ignored
    assert dut.empty.value == 1 and dut.full.value == 0, "must still be empty"
    dut._log.info("first in, first out: correct")


@cocotb.test()
async def random_against_model(dut):
    """3000 random clocks of writes and reads; a Python queue is the model."""
    await start(dut)
    random.seed(5)
    model = deque()                                 # Python's ready-made queue
    for clock_number in range(3000):
        write = random.randint(0, 1)
        read = random.randint(0, 1)
        data = random.randint(0, 255)

        was_full, was_empty = len(model) == 4, len(model) == 0   # what the model SHOULD do
        if read and not was_empty:
            model.popleft()                         # take from the front
        if write and not was_full:
            model.append(data)                      # add at the back

        await one_clock(dut, write, data, read)

        where = f"clock {clock_number}: write={write} read={read}"
        assert dut.empty.value == (len(model) == 0), f"{where}: empty flag wrong"
        assert dut.full.value == (len(model) == 4), f"{where}: full flag wrong"
        if model:
            got = int(dut.read_data.value)
            assert got == model[0], f"{where}: front byte should be {model[0]}, got {got}"
    dut._log.info("3000 random clocks: hardware matched the model every time")