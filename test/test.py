# SPDX-FileCopyrightText: © 2026 Raghav Dhariya, Nirupam Pal
# SPDX-License-Identifier: Apache-2.0
#
# Whole-chip tests, through the real pins only. GitHub runs them twice:
#   "test" job    : on the Verilog (RTL)
#   "gl_test" job : on the gate-level netlist (the real cells after synthesis)

import os

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge, Timer, with_timeout
from cocotbext.spi import SpiBus, SpiConfig, SpiMaster
from cocotbext.spi.devices.generic import SpiSlaveLoopback
from cocotbext.i2c import I2cMemory
from cocotbext.uart import UartSink, UartSource

GATE_LEVEL = os.environ.get("GATES") == "yes"     # long tests are skipped on the (slow) gate-level run

WRITE_PROG, WRITE_REG, WRITE_TX, READ_RX, STATUS = 0x01, 0x02, 0x03, 0x04, 0x05
CTRL, DIV_LO, DIV_HI, START0, START1, BASE0, BASE1, OWNER, SMCFG = range(9)   # register numbers
CRC_POLY_LO, CRC_POLY_HI, CRC_INIT_LO, CRC_INIT_HI, JMP_PINS = range(9, 14)

# The UART programs, as machine code. The chip starts empty; the host loads these.
RECEIVE = [0x2000, 0xDC87, 0x0803, 0x4001, 0x1883, 0x8080, 0x0000]           # lines 0-6, pin 0 = rx
SEND = [0xC001,   # 16: SET pins, 1        value first: idle high...
        0xC101,   # 17: SET pindirs, 1     ...then start driving pin 0
        0x8000,   # 18: PULL
        0xC087,   # 19: SET X, 7
        0xDC00,   # 20: SET pins, 0 [7]    start bit
        0x7801,   # 21: OUT pins, 1 [6]
        0x0095,   # 22: JMP X--, 21
        0xDC01,   # 23: SET pins, 1 [7]    stop bit
        0x0012]   # 24: JMP 18


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())   # 50 MHz
    dut.ena.value = 1
    for n in range(8):
        getattr(dut, f"ext{n}").value = 1                       # nobody outside pulls any pin low
    dut.rst_n.value = 0
    host = SpiMaster(SpiBus.from_entity(dut, cs_name="cs_n"),
                     SpiConfig(sclk_freq=4e6, cpol=False, cpha=False, msb_first=True,
                               frame_spacing_ns=500))
    await ClockCycles(dut.clk, 10)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 5)
    assert int(dut.uio_oe.value) == 0, "after reset the chip must not drive any protocol pin"
    return host


async def command(host, *frame):
    await host.write(list(frame), burst=True)
    return list(await host.read())


def words_to_bytes(words):
    out = []
    for w in words:
        out += [w >> 8, w & 0xFF]
    return out


async def load_uart(host, divisor, rx_pin=0, tx_pin=1):
    """Load both UART programs and put rx / tx on any real pins we like."""
    await command(host, WRITE_PROG, 0, *words_to_bytes(RECEIVE))
    await command(host, WRITE_PROG, 16, *words_to_bytes(SEND))
    await command(host, WRITE_REG, DIV_LO, divisor & 0xFF, DIV_HI, divisor >> 8,
                  START0, 0, START1, 16,
                  BASE0, rx_pin, BASE1, tx_pin, OWNER, 1 << tx_pin)
    await command(host, WRITE_REG, CTRL, 0b11)                  # run both state machines


async def echo_bytes(host, how_many):
    """The host's main loop: move every received byte back out."""
    moved = 0
    for _ in range(2000):
        reply = await command(host, READ_RX, 0)
        if reply[1] != 0:                                       # 0 = nothing received yet
            await command(host, WRITE_TX, reply[1])
            moved += 1
        if moved == how_many:
            return
    assert False, f"host only received {moved} of {how_many} bytes"


async def read_rx(host, how_many):
    """Read exactly how_many bytes from the RX FIFO, using STATUS to know when one is there
    (so a received 0x00 is not mistaken for 'empty')."""
    got = []
    for _ in range(2000):
        status = await command(host, STATUS, 0)
        if status[1] & 1 == 0:                                  # bit 0 = rx_empty
            reply = await command(host, READ_RX, 0)
            got.append(reply[1])
            if len(got) == how_many:
                return got
    assert False, f"only {len(got)} of {how_many} bytes arrived: {got}"


async def receive(receiver, how_many, ms=1):
    got = b""
    while len(got) < how_many:
        got += await with_timeout(receiver.read(1), ms, "ms")
    return got


@cocotb.test()
async def switched_off_machine_takes_nothing(dut):
    """A machine that is switched off (CTRL bit = 0) must not run ANY instruction, not even
    the one at its start line. Here that line is PULL: if it ran, the TX FIFO would be drained."""
    host = await start(dut)
    await command(host, WRITE_PROG, 16, *words_to_bytes([0x8000, 0x0010]))   # 16: PULL   17: JMP 16
    await command(host, WRITE_TX, 1, 2, 3, 4)                                # machine 1 is still OFF
    status = (await command(host, STATUS, 0))[1]
    dut._log.info(f"machine 1 off, 4 bytes written: STATUS = {status:03b} (bit 1 = TX FIFO full)")
    assert status & 0b010, "a switched-off machine must not take bytes from the TX FIFO"


@cocotb.test()
async def chip_loads_uart_and_sends(dut):
    """The host loads the UART programs over SPI; the chip then sends 'Hi!' on pin 1."""
    host = await start(dut)
    receiver = UartSink(dut.p1, baud=115200, bits=8)
    await load_uart(host, divisor=54)
    await command(host, WRITE_TX, *b"Hi!")
    got = await receive(receiver, 3)
    dut._log.info(f"UART receiver on pin 1 got {got!r}")
    assert got == b"Hi!", f"expected b'Hi!', got {got!r}"


@cocotb.test()
async def chip_runs_at_double_speed(dut):
    """Same programs, divisor 27: the chip must talk at 230400 baud."""
    host = await start(dut)
    receiver = UartSink(dut.p1, baud=230400, bits=8)
    await load_uart(host, divisor=27)
    await command(host, WRITE_TX, *b"fast")
    got = await receive(receiver, 4)
    dut._log.info(f"divisor 27: UART receiver at 230400 baud got {got!r}")
    assert got == b"fast", f"expected b'fast', got {got!r}"


@cocotb.test()
async def same_programs_on_other_pins(dut):
    """Same programs, new pin bases: rx on pin 5, tx on pin 6. Nothing else changes."""
    host = await start(dut)
    receiver = UartSink(dut.p6, baud=115200, bits=8)
    sender = UartSource(dut.ext5, baud=115200, bits=8)
    await load_uart(host, divisor=54, rx_pin=5, tx_pin=6)
    cocotb.start_soon(sender.write(b"OK"))
    await echo_bytes(host, 2)
    got = await receive(receiver, 2)
    dut._log.info(f"rx on pin 5, tx on pin 6: echoed {got!r}")
    assert got == b"OK", f"expected b'OK', got {got!r}"
    assert int(dut.uio_oe.value) == 1 << 6, "only pin 6 may be driven"


@cocotb.test()
async def open_drain_pin(dut):
    """I2C-style pin: value stays 0, the program only switches the direction.
    The chip must pull pin 3 low or let it go (pull-up makes it 1), and never drive it high."""
    host = await start(dut)
    program = [0xC000,   # 32: SET pins, 0          the value is always 0
               0xDD01,   # 33: SET pindirs, 1 [7]   drive: pin goes low
               0xDD00,   # 34: SET pindirs, 0 [7]   let go: pull-up makes it high
               0x0021]   # 35: JMP 33
    await command(host, WRITE_PROG, 32, *words_to_bytes(program))
    await command(host, WRITE_REG, DIV_LO, 4, DIV_HI, 0, START0, 32, BASE0, 3, OWNER, 0)
    await command(host, WRITE_REG, CTRL, 0b01)                  # run state machine 0 only

    seen, high_while_driven = set(), 0
    for _ in range(400):
        await FallingEdge(dut.clk)
        seen.add(int(dut.p3.value))
        if dut.uio_oe.value[3] == 1 and dut.uio_out.value[3] == 1:
            high_while_driven += 1
    dut._log.info(f"pin 3 was seen at {sorted(seen)}; clocks driven high: {high_while_driven}")
    assert seen == {0, 1}, "pin 3 should go both low (driven) and high (released)"
    assert high_while_driven == 0, "open drain: the chip must never drive the pin high"


# SPI controller, mode 0, biggest bit first. One machine does everything.
# Its pins: 0 = SCK, 1 = MOSI, 2 = MISO (input), 3 = CS.
SPI_MODE0 = [0xC008,   # 16: SET pins, 0b01000      CS high, SCK low, MOSI low
             0xC10B,   # 17: SET pindirs, 0b01011   SCK, MOSI, CS are outputs; MISO is an input
             0x8000,   # 18: PULL                   wait for a byte from the host
             0xC1B0,   # 19: SET pin 3, 0           CS low: start talking
             0xC087,   # 20: SET X, 7               8 bits
             0x6411,   # 21: OUT pins, pin 1 [1]    MOSI = next bit (biggest first)
             0xC181,   # 22: SET pin 0, 1           SCK rises: the device reads MOSI...
             0x4021,   # 23: IN pin 2               ...and we read MISO
             0xC180,   # 24: SET pin 0, 0           SCK falls: the device puts out its next bit
             0x0095,   # 25: JMP X--, 21
             0xC1B1,   # 26: SET pin 3, 1           CS high: done
             0x8080,   # 27: PUSH                   the byte we received -> host
             0x0012]   # 28: JMP 18


@cocotb.test()
async def spi_controller_mode0(dut):
    """The chip becomes an SPI controller on pins 4-7 and talks to an SPI device model.
    The device (a 'loopback') answers each byte with the byte it received the time before."""
    host = await start(dut)
    device = SpiSlaveLoopback(SpiBus(dut, sclk_name="p4", mosi_name="p5", miso_name="ext6", cs_name="p7"),
                              SpiConfig(cpol=False, cpha=False, msb_first=True))
    await command(host, WRITE_PROG, 16, *words_to_bytes(SPI_MODE0))
    await command(host, WRITE_REG, DIV_LO, 4, DIV_HI, 0, START1, 16, BASE1, 4,
                  OWNER, 0b1011_0000,               # machine 1 drives pins 4 (SCK), 5 (MOSI), 7 (CS)
                  SMCFG, 0b1011)                    # machine 1: TX FIFO + RX FIFO, biggest bit first
    await command(host, WRITE_REG, CTRL, 0b10)      # run machine 1 only
    sent = [0xA5, 0x3C, 0x81]
    await command(host, WRITE_TX, *sent)

    replies = await read_rx(host, 3)                # the bytes the chip read on MISO
    last = await with_timeout(device.get_contents(), 1, "ms")
    dut._log.info(f"chip sent {[hex(b) for b in sent]}; device answered {[hex(b) for b in replies]}; "
                  f"device holds {last:#04x}")
    assert replies == [0x00] + sent[:2], f"device answers 0 first, then each byte one frame later: {replies}"
    assert last == sent[2], "the device should have received the last byte too"


# I2C controller (write), 100 kHz, biggest bit first. Both pins are open drain:
# their values stay 0 and the program only switches directions (1 = pull low, 0 = let go).
# Its pins: 0 = SCL, 1 = SDA. The host sends each byte INVERTED (~byte), so that
# "OUT pindirs" pulls SDA low for a 0 bit and lets it go for a 1 bit.
I2C_WRITE = [0xC000,   # 16: SET pins, 0              both values 0 (open drain: we only ever pull low)
             0xC100,   # 17: SET pindirs, 0           let go of SCL and SDA: pull-ups make both high (idle)
             0x8000,   # 18: PULL                     wait for the first byte (address + read/write)
             0xCE11,   # 19: SET pindir 1, 1 [3]      START: SDA goes low while SCL is high
             0xCE01,   # 20: SET pindir 0, 1 [3]      SCL low
             0xC087,   # 21: SET X, 7                 8 bits
             0x6491,   # 22: OUT pindirs, pin 1 [1]   SDA = next bit (data comes inverted: 0 = let go = 1)
             0xC200,   # 23: SET pindir 0, 0          let go of SCL...
             0x2C01,   # 24: WAIT 1, pin 0 [3]        ...and wait until it is REALLY high (clock stretching)
             0xC201,   # 25: SET pindir 0, 1          SCL low
             0x0096,   # 26: JMP X--, 22
             0xC610,   # 27: SET pindir 1, 0 [1]      let go of SDA: the device answers ACK
             0xC200,   # 28: SET pindir 0, 0          SCL high
             0x2401,   # 29: WAIT 1, pin 0 [1]
             0x4011,   # 30: IN pin 1                 read ACK (0 = the device said yes)
             0xC601,   # 31: SET pindir 0, 1 [1]      SCL low
             0x01A6,   # 32: JMP TXDATA, 38           another byte waiting? send it
             0xCE11,   # 33: SET pindir 1, 1 [3]      STOP: SDA low...
             0xCE00,   # 34: SET pindir 0, 0 [3]      ...SCL high...
             0xCE10,   # 35: SET pindir 1, 0 [3]      ...then SDA high while SCL is high
             0x8080,   # 36: PUSH                     the ACK bits -> host
             0x0012,   # 37: JMP 18                   next transaction
             0x8000,   # 38: PULL                     take the next byte
             0x0015]   # 39: JMP 21                   and send it


async def load_i2c(host):
    """I2C on real pins 2 (SCL) and 3 (SDA), machine 1, 100 kHz."""
    await command(host, WRITE_PROG, 16, *words_to_bytes(I2C_WRITE))
    await command(host, WRITE_REG, DIV_LO, 56, DIV_HI, 0,         # 9 ticks per SCL period: 100 kHz
                  START1, 16, BASE1, 2, OWNER, 0b0000_1100,      # machine 1 owns pins 2 and 3
                  SMCFG, 0b1011)                                 # machine 1: both FIFOs, biggest bit first
    await command(host, WRITE_REG, CTRL, 0b10)


@cocotb.test()
async def i2c_controller_writes_memory(dut):
    """The chip becomes an I2C controller and writes 2 bytes into an I2C memory chip model (address 0x50)."""
    host = await start(dut)
    memory = I2cMemory(sda=dut.p3, sda_o=dut.ext3, scl=dut.p2, scl_o=dut.ext2, addr=0x50, size=256)
    await load_i2c(host)
    transaction = [0x50 << 1 | 0, 0x10, 0xDE, 0xAD]     # device 0x50 + write, memory address 0x10, data
    await command(host, WRITE_TX, *[~b & 0xFF for b in transaction])   # sent inverted (see I2C_WRITE)
    acks = (await read_rx(host, 1))[0] & 0b1111          # one ACK bit per byte, newest at bit 0
    stored = memory.read_mem(0x10, 2)
    dut._log.info(f"I2C: ACK bits {acks:04b} (0 = yes); memory at 0x10 now holds {stored.hex()}")
    assert acks == 0, f"every byte should be acknowledged, got {acks:04b}"
    assert stored == bytes([0xDE, 0xAD]), f"memory should hold de ad, got {stored.hex()}"


@cocotb.test()
async def i2c_wrong_address_gets_nack(dut):
    """Nobody lives at address 0x51: the chip must see NO acknowledge, and report it to the host."""
    host = await start(dut)
    I2cMemory(sda=dut.p3, sda_o=dut.ext3, scl=dut.p2, scl_o=dut.ext2, addr=0x50, size=256)
    await load_i2c(host)
    await command(host, WRITE_TX, ~(0x51 << 1) & 0xFF)
    acks = (await read_rx(host, 1))[0] & 0b1
    dut._log.info(f"I2C to empty address 0x51: ACK bit = {acks} (1 = nobody answered)")
    assert acks == 1, "an address nobody owns must not be acknowledged"


# Auto-baud: the chip MEASURES how long a bit lasts on a line whose speed nobody told it,
# then the host loads the UART at exactly that speed. The other side starts by sending 'U'
# (0x55): its start bit (0) is followed by a 1, so the first low pulse is exactly one bit long.
AUTOBAUD = [0x2001,   # 40: WAIT 1, pin 0        line idle (high)
            0x2000,   # 41: WAIT 0, pin 0        start bit begins
            0xE000,   # 42: MEASURE pin 0, 0     count ticks while the line stays low
            0x8100,   # 43: PUSH MLO             result, low byte  -> host
            0x8180,   # 44: PUSH MHI             result, high byte -> host
            0x002D]   # 45: JMP 45               done: wait here


async def measure_bit(host, line):
    """Run AUTOBAUD on machine 0 (divisor 1: 1 tick = 1 clock) while 'U' arrives; return clocks per bit."""
    await command(host, WRITE_REG, CTRL, 0)                         # stop (and reset) both machines
    await command(host, WRITE_PROG, 40, *words_to_bytes(AUTOBAUD))
    await command(host, WRITE_REG, DIV_LO, 1, DIV_HI, 0, START0, 40, BASE0, 0, OWNER, 0)
    await command(host, WRITE_REG, CTRL, 0b01)
    await line.write(b"U")
    lo, hi = await read_rx(host, 2)
    return hi << 8 | lo


@cocotb.test(skip=GATE_LEVEL)
async def auto_baud(dut):
    """For speeds the chip was never told: measure one bit, set the divisor from it, then talk at that speed."""
    host = await start(dut)
    for baud in [9600, 57600, 250000]:
        line = UartSource(dut.ext0, baud=baud, bits=8)
        clocks = await measure_bit(host, line)
        divisor = round(clocks / 8)                                # the UART programs use 8 ticks per bit
        dut._log.info(f"{baud} baud: one bit = {clocks} clocks (ideal {50e6 / baud:.1f}) -> divisor {divisor}")
        assert abs(clocks - 50e6 / baud) <= 4, "the measured bit length should be within a few clocks"
        await line.wait()                                          # let the rest of the 'U' finish first

        await command(host, WRITE_REG, CTRL, 0)
        receiver = UartSink(dut.p1, baud=baud, bits=8)
        await load_uart(host, divisor)
        cocotb.start_soon(line.write(b"ok"))
        await echo_bytes(host, 2)
        got = await receive(receiver, 2, ms=3)
        assert got == b"ok", f"{baud} baud: expected b'ok', got {got!r}"


async def write_tx_all(host, data):
    """Put bytes into the TX FIFO one at a time, waiting whenever it is full (it holds only 4)."""
    for byte in data:
        while (await command(host, STATUS, 0))[1] & 0b010:      # bit 1 = TX FIFO full
            pass
        await command(host, WRITE_TX, byte)


# Modbus RTU: UART bytes, then a CRC-16 that the CHIP computes and appends (low byte first).
# Machine 1, tx on pin 1, 115200 baud. Same byte-sending code as SEND, three times:
# for the data bytes, for the CRC's low byte, and for its high byte.
MODBUS_SEND = [0xC001,   # 16: SET pins, 1           idle high...
               0xC101,   # 17: SET pindirs, 1        ...then drive pin 0
               0xC280,   # 18: SET CRC               new frame: CRC starts again
               0x8000,   # 19: PULL                  next data byte
               0xC087,   # 20: SET X, 7
               0xDC00,   # 21: SET pins, 0 [7]       start bit
               0x7801,   # 22: OUT pins, 1 [6]       data bit (the CRC unit sees it too)
               0x0096,   # 23: JMP X--, 22
               0xDC01,   # 24: SET pins, 1 [7]       stop bit
               0x01D3,   # 25: JMP TXDATA, 19        more data waiting? send it
               0x8300,   # 26: PULL CRCLO            no: load the CRC's low byte...
               0xC087,   # 27: SET X, 7
               0xDC00,   # 28: SET pins, 0 [7]
               0x7801,   # 29: OUT pins, 1 [6]       (CRC bits do not change the CRC)
               0x009D,   # 30: JMP X--, 29
               0xDC01,   # 31: SET pins, 1 [7]
               0x8380,   # 32: PULL CRCHI            ...then its high byte
               0xC087,   # 33: SET X, 7
               0xDC00,   # 34: SET pins, 0 [7]
               0x7801,   # 35: OUT pins, 1 [6]
               0x00A3,   # 36: JMP X--, 35
               0xDC01,   # 37: SET pins, 1 [7]
               0x0012]   # 38: JMP 18                next frame


@cocotb.test()
async def modbus_frame_gets_crc(dut):
    """The chip sends a Modbus request and appends the CRC-16 itself. The receiver must see the
    published example frame 01 03 00 00 00 0A C5 CD ("read 10 registers from device 1")."""
    host = await start(dut)
    receiver = UartSink(dut.p1, baud=115200, bits=8)
    await command(host, WRITE_PROG, 16, *words_to_bytes(MODBUS_SEND))
    await command(host, WRITE_REG, DIV_LO, 54, DIV_HI, 0, START1, 16, BASE1, 1, OWNER, 0b10,
                  CRC_POLY_LO, 0x01, CRC_POLY_HI, 0xA0,          # CRC-16/MODBUS: 0xA001, smallest bit first
                  CRC_INIT_LO, 0xFF, CRC_INIT_HI, 0xFF,          # start value 0xFFFF
                  SMCFG, 0b01_0001)                              # machine 1: TX FIFO, feeds the CRC (OUT bits)
    await command(host, WRITE_REG, CTRL, 0b10)
    request = [0x01, 0x03, 0x00, 0x00, 0x00, 0x0A]
    await write_tx_all(host, request)
    got = await receive(receiver, 8)
    dut._log.info(f"Modbus frame on the wire: {got.hex(' ')}")
    assert got == bytes(request + [0xC5, 0xCD]), f"expected 01 03 00 00 00 0a c5 cd, got {got.hex(' ')}"


# SPI with a CRC: the chip keeps CS low for the whole message, then reports the CRC-16/XMODEM
# of everything it sent (biggest bit first) to the host. Pins: 0 = SCK, 1 = MOSI, 3 = CS.
SPI_CRC = [0xC008,   # 16: SET pins, 0b01000       CS high, SCK low
           0xC10B,   # 17: SET pindirs, 0b01011
           0xC280,   # 18: SET CRC                 new message
           0x8000,   # 19: PULL
           0xC1B0,   # 20: SET pin 3, 0            CS low
           0xC087,   # 21: SET X, 7
           0x6411,   # 22: OUT pins, pin 1 [1]     MOSI (the CRC unit sees it too)
           0xC181,   # 23: SET pin 0, 1            SCK high
           0xC180,   # 24: SET pin 0, 0            SCK low
           0x0096,   # 25: JMP X--, 22
           0x01DF,   # 26: JMP TXDATA, 31          more bytes? keep CS low and go on
           0xC1B1,   # 27: SET pin 3, 1            CS high: message over
           0x8280,   # 28: PUSH CRCHI              CRC -> host
           0x8200,   # 29: PUSH CRCLO
           0x0012,   # 30: JMP 18
           0x8000,   # 31: PULL
           0x0015]   # 32: JMP 21


@cocotb.test()
async def spi_message_crc(dut):
    """Same CRC unit, different CRC: XMODEM (0x1021, start 0, biggest bit first) over an SPI message.
    "123456789" must give the published check value 0x31C3."""
    host = await start(dut)
    await command(host, WRITE_PROG, 16, *words_to_bytes(SPI_CRC))
    await command(host, WRITE_REG, DIV_LO, 50, DIV_HI, 0, START1, 16, BASE1, 4, OWNER, 0b1011_0000,
                  CRC_POLY_LO, 0x21, CRC_POLY_HI, 0x10, CRC_INIT_LO, 0, CRC_INIT_HI, 0,
                  SMCFG, 0b01_1011)                              # machine 1: both FIFOs, biggest bit first, feeds the CRC
    await command(host, WRITE_REG, CTRL, 0b10)
    await write_tx_all(host, b"123456789")
    hi, lo = await read_rx(host, 2)
    dut._log.info(f"SPI message '123456789': chip's CRC-16/XMODEM = {hi << 8 | lo:#06x} (published 0x31c3)")
    assert hi << 8 | lo == 0x31C3


# JMP PIN: a program can now BRANCH on what it reads. Two small programs on machine 0.
# 1) A wire made of software: real pin 1 copies real pin 0, forever.
FOLLOW = [0xC211,   # 49: SET pindir 1, 1      drive pin 1
          0x0135,   # 50: JMP PIN, 53          the JMP pin (pin 0) is 1? go to 53
          0xC190,   # 51: SET pin 1, 0         no: pin 1 = 0
          0x0032,   # 52: JMP 50
          0xC191,   # 53: SET pin 1, 1         yes: pin 1 = 1
          0x0032]   # 54: JMP 50


@cocotb.test()
async def jmp_pin_follows_a_pin(dut):
    """JMP PIN branches on the JMP pin: the program makes pin 1 follow pin 0 (a wire made of software)."""
    host = await start(dut)
    await command(host, WRITE_PROG, 49, *words_to_bytes(FOLLOW))
    await command(host, WRITE_REG, DIV_LO, 1, DIV_HI, 0, START0, 49, BASE0, 0, OWNER, 0, JMP_PINS, 0)
    await command(host, WRITE_REG, CTRL, 0b01)
    pattern = [0, 1, 1, 0, 1, 0, 0, 1]
    for level in pattern:
        dut.ext0.value = level
        await ClockCycles(dut.clk, 12)                      # 2 synchronizer clocks + a few instructions
        assert int(dut.p1.value) == level, f"pin 1 should copy pin 0 ({level})"
    dut._log.info(f"pin 1 followed pin 0 through {pattern}")


# 2) WAIT with a timeout (what 1-Wire, I2C and many sensors need): wait up to ~42 ticks for a
#    device to pull pin 0 low. If it does, MEASURE its pulse and report the width; if not, report 0.
ANSWER_OR_TIMEOUT = [0xC094,   # 40: SET X, 20             up to 21 tries
                     0x022C,   # 41: JMP !PIN, 44          pin 0 low? the device answered
                     0x00A9,   # 42: JMP X--, 41           no: try again (2 ticks per try)
                     0x002F,   # 43: JMP 47                out of tries: timeout
                     0xE000,   # 44: MEASURE pin 0, 0      time the answer pulse
                     0x8100,   # 45: PUSH MLO              its width -> host
                     0x002E,   # 46: JMP 46
                     0x8080,   # 47: PUSH                  timeout: the empty ISR = 0 -> host
                     0x0030]   # 48: JMP 48


async def answer_or_timeout(dut, host, answer_after_us, pulse_us):
    await command(host, WRITE_REG, CTRL, 0)
    await command(host, WRITE_PROG, 40, *words_to_bytes(ANSWER_OR_TIMEOUT))
    await command(host, WRITE_REG, DIV_LO, 50, DIV_HI, 0, START0, 40, BASE0, 0, OWNER, 0, JMP_PINS, 0)
    await command(host, WRITE_REG, CTRL, 0b01)              # 1 tick = 1 us from here

    async def device():
        await Timer(answer_after_us, unit="us")
        dut.ext0.value = 0
        await Timer(pulse_us, unit="us")
        dut.ext0.value = 1
    if answer_after_us is not None:
        cocotb.start_soon(device())
    return (await read_rx(host, 1))[0]


@cocotb.test()
async def jmp_pin_wait_with_timeout(dut):
    """JMP !PIN in a loop = WAIT with a timeout: an answer is timed, no answer reports 0."""
    host = await start(dut)
    width = await answer_or_timeout(dut, host, answer_after_us=20, pulse_us=100)
    dut._log.info(f"device answered after 20 us with a 100 us pulse: chip measured {width} ticks")
    assert 95 <= width <= 101, f"the 100 us pulse should measure about 100 ticks, got {width}"
    late = await answer_or_timeout(dut, host, answer_after_us=80, pulse_us=100)
    dut._log.info(f"device answered after 80 us (too late): chip reported {late}")
    assert late == 0, "an answer after the timeout must be reported as 0"
    await Timer(200, unit="us")                             # let the late device's pulse end first
    none = await answer_or_timeout(dut, host, answer_after_us=None, pulse_us=0)
    dut._log.info(f"no device at all: chip reported {none}")
    assert none == 0, "no answer must be reported as 0"

@cocotb.test()
async def irq_says_data_is_waiting(dut):
    """The IRQ pin (uo_out[1]) goes to 1 as soon as a received byte waits in the RX FIFO, and back to 0
    once the host has read it. The host waits on the pin instead of asking with STATUS again and again."""
    host = await start(dut)
    assert int(dut.irq.value) == 0, "after reset nothing is waiting"
    await load_uart(host, divisor=54)
    sender = UartSource(dut.ext0, baud=115200, bits=8)
    await sender.write(b"Z")
    await with_timeout(RisingEdge(dut.irq), 200, "us")        # no polling: just wait for the pin
    got = (await command(host, READ_RX, 0))[1]
    await ClockCycles(dut.clk, 5)
    dut._log.info(f"IRQ went high, host read {bytes([got])!r}, IRQ is now {int(dut.irq.value)}")
    assert got == ord("Z")
    assert int(dut.irq.value) == 0, "after the host read the only byte, IRQ must go back to 0"

@cocotb.test(skip=GATE_LEVEL)
async def echo_back_to_back(dut):
    """A UART sender fires a whole sentence; the host echoes every byte. (RTL only: long.)"""
    host = await start(dut)
    receiver = UartSink(dut.p1, baud=115200, bits=8)
    sender = UartSource(dut.ext0, baud=115200, bits=8)
    await load_uart(host, divisor=54)
    message = b"Hello, chip!"
    cocotb.start_soon(sender.write(message))
    await echo_bytes(host, len(message))
    got = await receive(receiver, len(message), ms=2)
    dut._log.info(f"sent {message!r}, got back {got!r}")
    assert got == message, f"expected {message!r}, got {got!r}"