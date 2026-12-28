import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, Timer


def rotate_left(value, n):
    """Machine numbering -> real pins: machine pin k lands on real pin (k + n) mod 8."""
    return ((value << n) | (value >> (8 - n))) & 0xFF


def rotate_right(value, n):
    """Real pins -> machine numbering: machine pin k reads real pin (k + n) mod 8."""
    return ((value >> n) | (value << (8 - n))) & 0xFF


def model_outputs(base0, base1, owner, out0, oe0, out1, oe1):
    """What the real pins should show: each pin follows the machine that owns it."""
    real_out0, real_oe0 = rotate_left(out0, base0), rotate_left(oe0, base0)
    real_out1, real_oe1 = rotate_left(out1, base1), rotate_left(oe1, base1)
    uio_out = (owner & real_out1) | (~owner & 0xFF & real_out0)
    uio_oe = (owner & real_oe1) | (~owner & 0xFF & real_oe0)
    return uio_out, uio_oe


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())
    for name in ("uio_in", "base0", "base1", "owner", "sm0_out", "sm0_oe", "sm1_out", "sm1_oe"):
        getattr(dut, name).value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 2)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1


@cocotb.test()
async def machine_pin_0_lands_on_its_base(dut):
    """Machine 1 drives its pin 0 with base 6: only real pin 6 may move."""
    await start(dut)
    dut.base1.value = 6
    dut.owner.value = 0xFF                      # machine 1 owns every pin
    dut.sm1_out.value = 0b0000_0001             # machine pin 0 = 1
    dut.sm1_oe.value = 0b0000_0001              # and drive it
    await Timer(1, unit="ns")
    out, oe = int(dut.uio_out.value), int(dut.uio_oe.value)
    dut._log.info(f"base 6: uio_out={out:08b} uio_oe={oe:08b}")
    assert out == 0b0100_0000 and oe == 0b0100_0000, "machine pin 0 should appear on real pin 6"


@cocotb.test()
async def random_against_model(dut):
    """2000 random settings: outputs (instant) and inputs (2 clocks late) must match the model."""
    await start(dut)
    random.seed(9)
    history = [0xFF, 0xFF]                      # synchronizer: inputs appear 2 clocks later
    for step in range(2000):
        s = {name: random.randint(0, 255) for name in ("uio_in", "owner", "sm0_out", "sm0_oe", "sm1_out", "sm1_oe")}
        s["base0"], s["base1"] = random.randint(0, 7), random.randint(0, 7)
        for name, value in s.items():
            getattr(dut, name).value = value
        await FallingEdge(dut.clk)
        history.append(s["uio_in"])
        pins = history[-2]                      # what the synchronizer shows now

        out, oe = model_outputs(s["base0"], s["base1"], s["owner"],
                                s["sm0_out"], s["sm0_oe"], s["sm1_out"], s["sm1_oe"])
        assert int(dut.uio_out.value) == out, f"step {step}: uio_out wrong"
        assert int(dut.uio_oe.value) == oe, f"step {step}: uio_oe wrong"
        assert int(dut.sm0_in.value) == rotate_right(pins, s["base0"]), f"step {step}: sm0_in wrong"
        assert int(dut.sm1_in.value) == rotate_right(pins, s["base1"]), f"step {step}: sm1_in wrong"
    dut._log.info("2000 random settings: pin unit matched the model every time")