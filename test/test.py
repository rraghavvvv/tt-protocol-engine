# SPDX-FileCopyrightText: © 2026 Raghav Dhariya, Nirupam Pal
# SPDX-License-Identifier: Apache-2.0
#
# Whole-chip test, through the real pins only. GitHub runs it twice:
#   "test" job    : on the Verilog (RTL)
#   "gl_test" job : on the gate-level netlist (the real cells after synthesis)

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, with_timeout
from cocotbext.spi import SpiBus, SpiConfig, SpiMaster
from cocotbext.uart import UartSink

WRITE_PROG, WRITE_REG, WRITE_TX, READ_RX, STATUS = 0x01, 0x02, 0x03, 0x04, 0x05

# The UART programs, as machine code. The chip starts empty; the host loads these.
RECEIVE = [0x2000, 0xDC87, 0x0803, 0x4001, 0x1883, 0x8080, 0x0000]           # lines 0-6
SEND    = [0xC001, 0x8000, 0xC087, 0xDC00, 0x7801, 0x0094, 0xDC01, 0x0011]   # lines 16-23


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())   # 50 MHz
    dut.ena.value = 1
    dut.rx.value = 1
    dut.rst_n.value = 0
    host = SpiMaster(SpiBus.from_entity(dut, cs_name="cs_n"),
                     SpiConfig(sclk_freq=4e6, cpol=False, cpha=False, msb_first=True,
                               frame_spacing_ns=500))
    await ClockCycles(dut.clk, 10)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 5)
    return host


async def command(host, *frame):
    await host.write(list(frame), burst=True)
    return list(await host.read())


def words_to_bytes(words):
    out = []
    for w in words:
        out += [w >> 8, w & 0xFF]
    return out


async def load_uart(host, divisor):
    await command(host, WRITE_PROG, 0, *words_to_bytes(RECEIVE))
    await command(host, WRITE_PROG, 16, *words_to_bytes(SEND))
    await command(host, WRITE_REG, 1, divisor & 0xFF, 2, divisor >> 8, 3, 0, 4, 16)
    await command(host, WRITE_REG, 0, 0b11)                     # run both state machines


@cocotb.test()
async def chip_loads_uart_and_sends(dut):
    """The host loads the UART programs over SPI; the chip then sends 'Hi!' on uio[1]."""
    host = await start(dut)
    receiver = UartSink(dut.tx, baud=115200, bits=8)
    await load_uart(host, divisor=54)
    await command(host, WRITE_TX, *b"Hi!")
    got = b""
    while len(got) < 3:
        got += await with_timeout(receiver.read(1), 1, "ms")
    dut._log.info(f"UART receiver on uio[1] got {got!r}")
    assert got == b"Hi!", f"expected b'Hi!', got {got!r}"


@cocotb.test()
async def chip_runs_at_double_speed(dut):
    """Same programs, divisor 27: the chip must talk at 230400 baud."""
    host = await start(dut)
    receiver = UartSink(dut.tx, baud=230400, bits=8)
    await load_uart(host, divisor=27)
    await command(host, WRITE_TX, *b"fast")
    got = b""
    while len(got) < 4:
        got += await with_timeout(receiver.read(1), 1, "ms")
    dut._log.info(f"divisor 27: UART receiver at 230400 baud got {got!r}")
    assert got == b"fast", f"expected b'fast', got {got!r}"