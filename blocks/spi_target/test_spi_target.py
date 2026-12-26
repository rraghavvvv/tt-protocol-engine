import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge
from cocotbext.spi import SpiBus, SpiConfig, SpiMaster

FIRST_REPLY = 0x99     # what the chip sends back during the very first byte


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())   # 50 MHz chip clock
    dut.tx_byte.value = FIRST_REPLY
    dut.rst_n.value = 0
    host = SpiMaster(SpiBus.from_entity(dut, cs_name="cs_n"),
                     SpiConfig(sclk_freq=1e6, cpol=False, cpha=False, msb_first=True))
    await ClockCycles(dut.clk, 3)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 5)                               # let the synchronizer fill up
    return host


async def echo_back(dut, received):
    """Plays the rest of the chip: note every byte that arrives and send it back next time."""
    while True:
        await RisingEdge(dut.clk)
        if dut.rx_valid.value == 1:
            byte = int(dut.rx_byte.value)
            received.append(byte)
            dut.tx_byte.value = byte


@cocotb.test()
async def talks_both_ways(dut):
    """The host sends 4 bytes in one frame; the chip must receive them and echo each one back a byte later."""
    host = await start(dut)
    received = []
    cocotb.start_soon(echo_back(dut, received))

    sent = [0xA5, 0x3C, 0x01, 0xFF]
    await host.write(sent, burst=True)                          # burst = cs_n stays low for all 4
    replies = list(await host.read())
    dut._log.info(f"host sent {[hex(b) for b in sent]}, chip received {[hex(b) for b in received]}")
    dut._log.info(f"host read back {[hex(b) for b in replies]}")

    assert received == sent, f"chip received {received}, expected {sent}"
    assert replies == [FIRST_REPLY] + sent[:-1], f"host read back {replies}"
    dut._log.info("both directions correct")


@cocotb.test()
async def random_bytes(dut):
    """200 random bytes, in frames of random length: nothing lost, nothing changed, in both directions."""
    host = await start(dut)
    received = []
    cocotb.start_soon(echo_back(dut, received))
    random.seed(7)

    sent, replies = [], []
    while len(sent) < 200:
        frame = [random.randint(0, 255) for _ in range(random.randint(1, 8))]
        await host.write(frame, burst=True)
        replies += list(await host.read())
        sent += frame

    assert received == sent, "chip received the wrong bytes"
    assert replies == [FIRST_REPLY] + sent[:-1], "host read back the wrong bytes"
    dut._log.info(f"{len(sent)} random bytes: received and echoed correctly")