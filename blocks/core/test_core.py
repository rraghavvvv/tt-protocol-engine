import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, with_timeout
from cocotbext.uart import UartSink

CLOCK_NS = 20          # 50 MHz
DIVISOR = 54           # 50 MHz / 54 / 8 ticks per bit = about 115,741 baud


async def start(dut, first_byte):
    cocotb.start_soon(Clock(dut.clk, CLOCK_NS, unit="ns").start())
    dut.divisor.value = DIVISOR
    dut.tx_data.value = first_byte
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 3)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1


@cocotb.test()
async def sends_real_uart_bytes(dut):
    """A UART receiver model listens to the tx pin at 115200 baud and must read our bytes."""
    await start(dut, ord("H"))
    await ClockCycles(dut.clk, 20)                  # let the line settle high (idle) first
    receiver = UartSink(dut.tx, baud=115200, bits=8)

    received = b""
    for letter in b"HI!":
        dut.tx_data.value = letter                  # the byte PULL will take next
        got = await with_timeout(receiver.read(1), 1, "ms")
        dut._log.info(f"receiver got {got!r}")
        received += got

    assert received == b"HI!", f"expected b'HI!', receiver got {received!r}"
    dut._log.info("a real UART receiver read 'HI!' from our chip")