from collections import deque

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge, Timer
from cocotbext.spi import SpiBus, SpiConfig, SpiMaster

WRITE_PROG, WRITE_REG, WRITE_TX, READ_RX, STATUS = 0x01, 0x02, 0x03, 0x04, 0x05


class FakeChip:
    """Plays everything around the host interface: program memory, TX FIFO and RX FIFO."""

    def __init__(self, dut):
        self.dut = dut
        self.memory = {}             # line -> instruction, filled by prog_we pulses
        self.tx_fifo = []            # bytes the host put in the TX FIFO
        self.rx_fifo = deque()       # bytes waiting for the host to read
        cocotb.start_soon(self.run())

    async def run(self):
        dut = self.dut
        while True:
            dut.tx_full.value = 0
            dut.rx_empty.value = int(not self.rx_fifo)
            dut.rx_data.value = self.rx_fifo[0] if self.rx_fifo else 0
            await RisingEdge(dut.clk)
            if dut.prog_we.value == 1:
                self.memory[int(dut.prog_addr.value)] = int(dut.prog_data.value)
            if dut.tx_write.value == 1:
                self.tx_fifo.append(int(dut.tx_data.value))
            if dut.rx_read.value == 1:
                self.rx_fifo.popleft()
            await FallingEdge(dut.clk)


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())   # 50 MHz chip clock
    dut.rst_n.value = 0
    host = SpiMaster(SpiBus.from_entity(dut, cs_name="cs_n"),
                     SpiConfig(sclk_freq=2e6, cpol=False, cpha=False, msb_first=True,
                               frame_spacing_ns=500))      # cs_n must stay high long enough to be seen
    chip = FakeChip(dut)
    await ClockCycles(dut.clk, 3)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 5)
    return host, chip


async def command(host, *frame):
    """Send one command frame; return what came back."""
    await host.write(list(frame), burst=True)
    return list(await host.read())


@cocotb.test()
async def loads_a_program(dut):
    """WRITE_PROG at line 16 with 3 instructions: they must land in lines 16, 17, 18."""
    host, chip = await start(dut)
    program = [0xC001, 0x8000, 0xC087]
    frame = [WRITE_PROG, 16]
    for instr in program:
        frame += [instr >> 8, instr & 0xFF]           # high byte, then low byte
    await command(host, *frame)
    await ClockCycles(dut.clk, 5)
    dut._log.info(f"memory now holds {{line: hex}}: { {k: hex(v) for k, v in chip.memory.items()} }")
    assert chip.memory == {16: 0xC001, 17: 0x8000, 18: 0xC087}, "program landed in the wrong place"
    dut._log.info("program written to lines 16, 17, 18")


@cocotb.test()
async def sets_registers(dut):
    """WRITE_REG: divisor, start lines, pin bases, pin owner, machine setup, then turn both machines on."""
    host, chip = await start(dut)
    assert int(dut.smcfg.value) == 0b0001, "after reset: machine 1 sends, machine 0 receives, LSB first"
    await command(host, WRITE_REG, 1, 54, 2, 0, 3, 0, 4, 16, 5, 5, 6, 6, 7, 0b0100_0000, 8, 0b1011, 0, 0b11)
    await ClockCycles(dut.clk, 5)
    got = (int(dut.divisor.value), int(dut.start0.value), int(dut.start1.value),
           int(dut.base0.value), int(dut.base1.value), int(dut.owner.value),
           int(dut.smcfg.value), int(dut.sm_enable.value))
    dut._log.info(f"divisor={got[0]} start0={got[1]} start1={got[2]} base0={got[3]} base1={got[4]} "
                  f"owner={got[5]:08b} smcfg={got[6]:04b} enable={got[7]:02b}")
    assert got == (54, 0, 16, 5, 6, 0b0100_0000, 0b1011, 0b11), f"registers wrong: {got}"
    dut._log.info("registers set correctly")


@cocotb.test()
async def tx_rx_and_status(dut):
    """WRITE_TX puts bytes in the TX FIFO; READ_RX takes bytes out of the RX FIFO; STATUS reports."""
    host, chip = await start(dut)
    await command(host, WRITE_TX, *b"Hi!")
    await ClockCycles(dut.clk, 5)
    assert bytes(chip.tx_fifo) == b"Hi!", f"TX FIFO got {bytes(chip.tx_fifo)!r}"

    reply = await command(host, STATUS, 0)
    assert reply[1] & 1 == 1, "STATUS should say the RX FIFO is empty"

    chip.rx_fifo.extend(b"OK")                        # pretend the chip received "OK"
    reply = await command(host, STATUS, 0)
    assert reply[1] & 1 == 0, "STATUS should say the RX FIFO has data"

    reply = await command(host, READ_RX, 0, 0, 0)     # 3 dummy bytes: 'O', 'K', then empty -> 0
    dut._log.info(f"READ_RX replies (after the command byte): {bytes(reply[1:])!r}")
    assert bytes(reply[1:]) == b"OK\x00", f"READ_RX gave {bytes(reply[1:])!r}"
    assert not chip.rx_fifo, "both bytes should have been removed from the RX FIFO"
    dut._log.info("TX, RX and STATUS all correct")


@cocotb.test()
async def byte_arriving_mid_read_is_not_lost(dut):
    """A byte lands in the RX FIFO while a READ_RX is already under way: it must not be lost."""
    host, chip = await start(dut)

    async def arrive_late():
        await Timer(7, unit="us")                     # during the dummy byte, after the reply was chosen
        chip.rx_fifo.append(0x42)
    cocotb.start_soon(arrive_late())

    reply = await command(host, READ_RX, 0)
    dut._log.info(f"first READ_RX reply: {reply[1]:#04x}; RX FIFO afterwards: {list(chip.rx_fifo)}")
    assert reply[1] == 0x00, "the FIFO was empty when the reply was chosen, so the reply must be 0"
    assert list(chip.rx_fifo) == [0x42], "the late byte was removed without being sent: LOST"

    reply = await command(host, READ_RX, 0)
    assert reply[1] == 0x42, f"the next READ_RX should return the late byte, got {reply[1]:#04x}"
    dut._log.info("the late byte waited in the FIFO and came out on the next read")


@cocotb.test()
async def crc_registers(dut):
    """Registers 9-12 set the CRC's formula and start value. Writing the start value (11, 12)
    must also restart the CRC: one crc_load pulse per write. Writing the formula (9, 10) must not."""
    host, chip = await start(dut)
    loads = 0

    async def count_loads():
        nonlocal loads
        while True:
            await RisingEdge(dut.clk)
            loads += int(dut.crc_load.value)

    cocotb.start_soon(count_loads())
    await command(host, WRITE_REG, 9, 0x01, 10, 0xA0)                  # formula 0xA001
    await ClockCycles(dut.clk, 5)
    assert loads == 0, "writing the formula must not restart the CRC"
    await command(host, WRITE_REG, 11, 0xFF, 12, 0xEE, 8, 0b11_0001)   # start value 0xEEFF, CRC setup bits
    await ClockCycles(dut.clk, 5)
    poly, init, smcfg = int(dut.crc_poly.value), int(dut.crc_init.value), int(dut.smcfg.value)
    dut._log.info(f"crc_poly={poly:#06x} crc_init={init:#06x} smcfg={smcfg:06b} restarts={loads}")
    assert (poly, init, smcfg) == (0xA001, 0xEEFF, 0b11_0001)
    assert loads == 2, f"each start-value write should restart the CRC once, saw {loads}"


@cocotb.test()
async def jmp_pins_register(dut):
    """Register 13 holds both machines' JMP pins: bits 2-0 machine 0, bits 5-3 machine 1. Reset = 0."""
    host, chip = await start(dut)
    assert int(dut.jmp_pins.value) == 0, "after reset both JMP pins are pin 0"
    await command(host, WRITE_REG, 13, 0b101_011)                      # machine 1: pin 5, machine 0: pin 3
    await ClockCycles(dut.clk, 5)
    got = int(dut.jmp_pins.value)
    dut._log.info(f"jmp_pins = {got:06b}: machine 0 -> pin {got & 7}, machine 1 -> pin {got >> 3}")
    assert got == 0b101_011