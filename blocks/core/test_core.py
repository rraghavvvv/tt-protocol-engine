import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, with_timeout
from cocotbext.uart import UartSink, UartSource

CLOCK_NS = 20          # 50 MHz
DIVISOR = 54           # 50 MHz / 54 / 8 ticks per bit = about 115,741 baud
MESSAGE = b"Hello, chip!"


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, CLOCK_NS, unit="ns").start())
    dut.divisor.value = DIVISOR
    dut.rx.value = 1                  # an idle UART line is high
    dut.tx_write.value = 0
    dut.tx_write_data.value = 0
    dut.rx_read.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 3)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1


async def host(dut):
    """Plays the host: move every byte from the RX FIFO into the TX FIFO (echo)."""
    while True:
        await FallingEdge(dut.clk)
        move = (dut.rx_empty.value == 0) and (dut.tx_full.value == 0)
        dut.rx_read.value = int(move)                       # take the front byte out...
        dut.tx_write.value = int(move)                      # ...and put it in to be sent
        dut.tx_write_data.value = dut.rx_read_data.value


@cocotb.test()
async def echoes_back_to_back_bytes(dut):
    """Send a whole message with no gaps; it must all come back, in order."""
    await start(dut)
    sender = UartSource(dut.rx, baud=115200, bits=8)
    await ClockCycles(dut.clk, 20)                    # let tx settle high (idle) first
    receiver = UartSink(dut.tx, baud=115200, bits=8)
    cocotb.start_soon(host(dut))

    await sender.write(MESSAGE)                       # all 12 bytes, back to back, no pauses
    echoed = b""
    while len(echoed) < len(MESSAGE):
        echoed += await with_timeout(receiver.read(1), 2, "ms")
    dut._log.info(f"sent {MESSAGE!r}, got back {echoed!r}")

    assert echoed == MESSAGE, f"expected {MESSAGE!r}, got {echoed!r}"
    dut._log.info("listened and talked at the same time: every byte came back")