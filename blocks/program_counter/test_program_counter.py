import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge


async def start(dut, start_addr=0):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())  # 50 MHz
    dut.start_addr.value = start_addr
    dut.step.value = 0
    dut.jump.value = 0
    dut.jump_addr.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 2)
    await FallingEdge(dut.clk)
    assert dut.pc.value == start_addr, f"PC must be {start_addr} after reset"
    dut.rst_n.value = 1


async def one_clock(dut, step, jump=0, addr=0):
    """Set the inputs, let one rising edge happen, return the new PC."""
    dut.step.value = step
    dut.jump.value = jump
    dut.jump_addr.value = addr
    await FallingEdge(dut.clk)   # one full clock later: the PC has updated and settled
    return int(dut.pc.value)


@cocotb.test()
async def next_hold_jump_wrap(dut):
    await start(dut)

    for expected in range(1, 6):                       # next: 1, 2, 3, 4, 5
        assert await one_clock(dut, step=1) == expected

    for _ in range(5):                                 # hold: stays at 5
        assert await one_clock(dut, step=0) == 5, "PC moved without a step"

    assert await one_clock(dut, step=1, jump=1, addr=40) == 40, "jump to 40 failed"
    assert await one_clock(dut, step=1) == 41, "next after jump failed"

    assert await one_clock(dut, step=1, jump=1, addr=63) == 63
    assert await one_clock(dut, step=1) == 0, "PC should wrap from 63 to 0"

    assert await one_clock(dut, step=0, jump=1, addr=10) == 0, "jump without step must do nothing"
    dut._log.info("next, hold, jump and wrap all correct")


@cocotb.test()
async def random_against_model(dut):
    await start(dut)
    random.seed(1)
    model_pc = 0                                       # the Python "reference model"

    for clock_number in range(1000):
        step = random.randint(0, 1)
        jump = random.randint(0, 1)
        addr = random.randint(0, 63)

        if step:                                       # what the PC SHOULD do
            model_pc = addr if jump else (model_pc + 1) % 64

        got = await one_clock(dut, step, jump, addr)   # what the hardware DID
        assert got == model_pc, (
            f"clock {clock_number}: step={step} jump={jump} addr={addr} "
            f"-> expected {model_pc}, hardware gave {got}"
        )

    dut._log.info("1000 random clocks: hardware matched the model every time")


@cocotb.test()
async def resets_to_start_address(dut):
    """A second program starting at line 16: reset must put the PC there."""
    await start(dut, start_addr=16)
    assert await one_clock(dut, step=1) == 17, "next after starting at 16 should be 17"
    dut._log.info("reset went to line 16, then counted on from there")