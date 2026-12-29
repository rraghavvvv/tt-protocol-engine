# Tests for the CRC unit: famous CRCs from their published "check" values, then a random model test.
import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge


def model(poly, init, msb_first, bits):
    """The CRC unit in Python, one bit at a time (same formula as crc.v)."""
    crc = init
    for b in bits:
        if msb_first:
            fb = (crc >> 15) ^ b
            crc = ((crc << 1) & 0xFFFF) ^ (poly if fb else 0)
        else:
            fb = (crc & 1) ^ b
            crc = (crc >> 1) ^ (poly if fb else 0)
    return crc


def bits_of(data, msb_first):
    """The bits of each byte in the order they travel on the wire."""
    order = range(7, -1, -1) if msb_first else range(8)
    return [(byte >> i) & 1 for byte in data for i in order]


async def setup(dut):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())
    dut.rst_n.value = 0
    dut.load.value = 0
    dut.feed.value = 0
    dut.bit_in.value = 0
    dut.poly.value = 0
    dut.init.value = 0
    dut.msb_first.value = 0
    await ClockCycles(dut.clk, 2)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1


async def run(dut, poly, init, msb_first, bits):
    """Load init, feed the bits one per clock (with random idle clocks between), return the CRC."""
    dut.poly.value = poly
    dut.init.value = init
    dut.msb_first.value = msb_first
    dut.load.value = 1
    await FallingEdge(dut.clk)
    dut.load.value = 0
    for b in bits:
        dut.feed.value = 1
        dut.bit_in.value = b
        await FallingEdge(dut.clk)
        dut.feed.value = 0
        dut.bit_in.value = random.randint(0, 1)          # junk while not feeding: must be ignored
        for _ in range(random.randint(0, 2)):
            await FallingEdge(dut.clk)
    return int(dut.value.value)


@cocotb.test()
async def famous_crcs(dut):
    """One unit, five different CRCs, each checked against its published value for "123456789"."""
    await setup(dut)
    data = b"123456789"
    #  name,           poly,   init,   msb_first, how to read the result,             published check value
    crcs = [
        ("CRC-16/MODBUS", 0xA001, 0xFFFF, 0, lambda c: c,                  0x4B37),
        ("CRC-16/XMODEM", 0x1021, 0x0000, 1, lambda c: c,                  0x31C3),
        ("CRC-8/MAXIM",   0x008C, 0x0000, 0, lambda c: c & 0xFF,           0xA1),   # 1-Wire sensors
        ("CRC-7/MMC",     0x09 << 9, 0,   1, lambda c: c >> 9,             0x75),   # SD cards
        ("CRC-5/USB",     0x0014, 0x001F, 0, lambda c: (c & 0x1F) ^ 0x1F,  0x19),   # USB tokens
    ]
    for name, poly, init, msb_first, result, check in crcs:
        got = result(await run(dut, poly, init, msb_first, bits_of(data, msb_first)))
        dut._log.info(f"{name:14s}: got {got:#06x}, published {check:#06x}")
        assert got == check, f"{name}: got {got:#x}, expected {check:#x}"


@cocotb.test()
async def random_vs_model(dut):
    """200 random polynomials, starting values, directions and messages, against the Python model."""
    await setup(dut)
    for _ in range(200):
        poly, init, msb_first = random.getrandbits(16), random.getrandbits(16), random.randint(0, 1)
        bits = [random.randint(0, 1) for _ in range(random.randint(1, 40))]
        got = await run(dut, poly, init, msb_first, bits)
        assert got == model(poly, init, msb_first, bits), f"poly {poly:#x} init {init:#x} msb {msb_first}"