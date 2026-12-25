import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge, with_timeout
from cocotbext.uart import UartSink, UartSource

CLOCK_NS = 20          # 50 MHz
DIVISOR = 54           # 50 MHz / 54 / 8 ticks per bit = about 115,741 baud


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, CLOCK_NS, unit="ns").start())
    dut.divisor.value = DIVISOR
    dut.tx_data.value = 0
    dut.rx.value = 1                  # an idle UART line is high
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 3)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1


async def host(dut):
    """Plays the host: every time the chip PUSHes a byte, give it back to be sent (echo)."""
    while True:
        await RisingEdge(dut.clk)
        if dut.rx_valid.value == 1:
            byte = int(dut.rx_data.value)
            dut._log.info(f"chip received {chr(byte)!r}")
            dut.tx_data.value = byte


@cocotb.test()
async def echoes_real_uart_bytes(dut):
    """A UART sender talks to the chip's rx pin; a UART receiver must hear the same bytes back on tx."""
    await start(dut)
    sender = UartSource(dut.rx, baud=115200, bits=8)
    await ClockCycles(dut.clk, 20)                  # let tx settle high (idle) first
    receiver = UartSink(dut.tx, baud=115200, bits=8)
    cocotb.start_soon(host(dut))

    echoed = b""
    for letter in b"HI!":
        await sender.write(bytes([letter]))        # send one byte into the chip
        got = await with_timeout(receiver.read(1), 1, "ms")
        dut._log.info(f"receiver got {got!r}")
        echoed += got
        await ClockCycles(dut.clk, 2 * 8 * DIVISOR)  # pause 2 bit-times: the chip must finish its stop bit first
    assert echoed == b"HI!", f"expected b'HI!' echoed back, got {echoed!r}"
    dut._log.info("the chip received 'HI!' and sent it back correctly")