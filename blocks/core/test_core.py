import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, with_timeout
from cocotbext.spi import SpiBus, SpiConfig, SpiMaster
from cocotbext.uart import UartSink, UartSource

WRITE_PROG, WRITE_REG, WRITE_TX, READ_RX, STATUS = 0x01, 0x02, 0x03, 0x04, 0x05

# The UART programs, as machine code. Nothing is inside the chip until the host sends these.
RECEIVE = [0x2000, 0xDC87, 0x0803, 0x4001, 0x1883, 0x8080, 0x0000]           # lines 0-6
SEND    = [0xC001, 0x8000, 0xC087, 0xDC00, 0x7801, 0x0094, 0xDC01, 0x0011]   # lines 16-23


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())   # 50 MHz chip clock
    dut.rx.value = 1
    dut.rst_n.value = 0
    host = SpiMaster(SpiBus.from_entity(dut, cs_name="cs_n"),
                     SpiConfig(sclk_freq=4e6, cpol=False, cpha=False, msb_first=True,
                               frame_spacing_ns=500))
    await ClockCycles(dut.clk, 3)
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
    """What the host does after power-up: load both programs, set the registers, start the machines."""
    await command(host, WRITE_PROG, 0, *words_to_bytes(RECEIVE))
    await command(host, WRITE_PROG, 16, *words_to_bytes(SEND))
    await command(host, WRITE_REG, 1, divisor & 0xFF, 2, divisor >> 8, 3, 0, 4, 16)
    await command(host, WRITE_REG, 0, 0b11)                     # run both state machines


@cocotb.test()
async def host_loads_program_then_sends(dut):
    """Load the UART programs over SPI, then send 'Hi!' through the TX FIFO."""
    host = await start(dut)
    receiver = UartSink(dut.tx, baud=115200, bits=8)
    await load_uart(host, divisor=54)
    await command(host, WRITE_TX, *b"Hi!")
    got = b""
    while len(got) < 3:
        got += await with_timeout(receiver.read(1), 1, "ms")
    dut._log.info(f"program loaded over SPI; UART receiver got {got!r}")
    assert got == b"Hi!", f"expected b'Hi!', got {got!r}"


@cocotb.test()
async def echo_through_the_host(dut):
    """A UART sender talks to rx; the host reads the RX FIFO over SPI and writes each byte back."""
    host = await start(dut)
    receiver = UartSink(dut.tx, baud=115200, bits=8)
    sender = UartSource(dut.rx, baud=115200, bits=8)
    await load_uart(host, divisor=54)

    message = b"Hello, chip!"
    cocotb.start_soon(sender.write(message))                    # back to back, no pauses, in the background
    moved = 0
    for _ in range(1000):                                       # the host's main loop (with a limit)
        reply = await command(host, READ_RX, 0)
        if reply[1] != 0:                                       # 0 = nothing received yet
            await command(host, WRITE_TX, reply[1])
            moved += 1
        if moved == len(message):
            break
    assert moved == len(message), f"host only received {moved} of {len(message)} bytes"

    echoed = b""
    while len(echoed) < len(message):
        echoed += await with_timeout(receiver.read(1), 2, "ms")
    dut._log.info(f"sent {message!r}, got back {echoed!r}")
    assert echoed == message, f"expected {message!r}, got {echoed!r}"


@cocotb.test()
async def reconfigure_to_double_speed(dut):
    """Same programs, new divisor (27): the chip must now talk at 230400 baud."""
    host = await start(dut)
    receiver = UartSink(dut.tx, baud=230400, bits=8)
    await load_uart(host, divisor=27)
    await command(host, WRITE_TX, *b"fast")
    got = b""
    while len(got) < 4:
        got += await with_timeout(receiver.read(1), 1, "ms")
    dut._log.info(f"divisor 27: UART receiver at 230400 baud got {got!r}")
    assert got == b"fast", f"expected b'fast', got {got!r}"