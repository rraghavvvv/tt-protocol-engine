import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, Timer


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())  # 50 MHz
    dut.we.value = 0
    dut.waddr.value = 0
    dut.wdata.value = 0
    dut.raddr_a.value = 0
    dut.raddr_b.value = 0
    await FallingEdge(dut.clk)


async def write(dut, addr, data):
    """Write one line: set the inputs, let one rising edge happen."""
    dut.we.value = 1
    dut.waddr.value = addr
    dut.wdata.value = data
    await FallingEdge(dut.clk)
    dut.we.value = 0
    dut.waddr.value = random.randint(0, 63)       # junk on the write port while we = 0:
    dut.wdata.value = random.randint(0, 0xFFFF)   # the memory must IGNORE it


async def read(dut, addr_a, addr_b):
    """Read two lines at once through the two ports."""
    dut.raddr_a.value = addr_a
    dut.raddr_b.value = addr_b
    await Timer(1, unit="ns")                     # reading is combinational: give it a moment
    return int(dut.rdata_a.value), int(dut.rdata_b.value)


@cocotb.test()
async def write_all_read_all(dut):
    """Fill all 64 lines with different values, then read every line back through both ports."""
    await start(dut)
    values = [(line * 0x0101) ^ 0xA5C3 for line in range(64)]     # a different value per line
    for line, value in enumerate(values):
        await write(dut, line, value)
    for line in range(64):
        a, b = await read(dut, line, 63 - line)                  # port B reads from the other end
        assert a == values[line], f"port A line {line}: expected {values[line]:#06x}, got {a:#06x}"
        assert b == values[63 - line], f"port B line {63 - line}: wrong value {b:#06x}"
    dut._log.info("all 64 lines written and read back through both ports")


@cocotb.test()
async def random_against_model(dut):
    """2000 random writes and reads; a Python list of 64 numbers is the model."""
    await start(dut)
    random.seed(8)
    model = [None] * 64                           # None = never written
    for step in range(2000):
        if random.random() < 0.5:                 # half the time: write a random line
            addr, data = random.randint(0, 63), random.randint(0, 0xFFFF)
            await write(dut, addr, data)
            model[addr] = data
        else:                                     # otherwise: read two random written lines
            written = [i for i in range(64) if model[i] is not None]
            if not written:
                continue
            ra, rb = random.choice(written), random.choice(written)
            a, b = await read(dut, ra, rb)
            assert a == model[ra] and b == model[rb], f"step {step}: read mismatch"
            await FallingEdge(dut.clk)
    dut._log.info("2000 random steps: memory matched the model every time")