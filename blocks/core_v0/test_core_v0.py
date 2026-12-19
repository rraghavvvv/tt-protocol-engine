import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge

# The same program as program_rom.v, as numbers. Must match it exactly.
PROGRAM = [
    0b110_000_000_00_00001,   # SET pins, 1
    0b110_000_000_00_00000,   # SET pins, 0
    0b000_000_000_0_000000,   # JMP 0
]


def model_step(pc, pins):
    """Our tiny reference model: what ONE instruction should do."""
    instr = PROGRAM[pc] if pc < len(PROGRAM) else 0   # empty lines = JMP 0
    opcode = instr >> 13
    if opcode == 0b110:                  # SET pins, value
        return (pc + 1) % 64, instr & 0b11111
    if opcode == 0b000:                  # JMP address
        return instr & 0b111111, pins
    raise ValueError(f"model doesn't know opcode {opcode:03b}")


async def start(dut, divisor):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())  # 50 MHz
    dut.divisor.value = divisor
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 3)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1


@cocotb.test()
async def blink_pattern(dut):
    """Human-readable check: with N = 3, LED on for 3 clocks, off for 6."""
    await start(dut, divisor=3)
    samples = []
    for _ in range(60):
        await FallingEdge(dut.clk)
        samples.append(int(dut.pins.value))

    # turn [0,0,1,1,1,0,0,0,0,0,0,1,...] into runs: [(1,3), (0,6), ...]
    runs = []
    for v in samples:
        if runs and runs[-1][0] == v:
            runs[-1][1] += 1
        else:
            runs.append([v, 1])
    full_runs = runs[1:-1]                       # first and last may be cut off
    dut._log.info(f"(value, clocks) runs: {full_runs}")
    assert len(full_runs) >= 6, f"the LED hardly blinked: runs = {runs}"
    for value, length in full_runs:
        expected = 3 if value == 1 else 6        # SET 1 = 1 step; SET 0 + JMP = 2 steps
        assert length == expected, f"pins={value} lasted {length} clocks, expected {expected}"
    dut._log.info("blink pattern correct: on 3 clocks, off 6 clocks")


@cocotb.test()
async def lockstep_with_model(dut):
    """Every clock, compare the hardware's PC and pins with the model."""
    await start(dut, divisor=2)
    model_pc, model_pins = 0, 0
    for clock_number in range(200):
        await FallingEdge(dut.clk)
        hw_pc, hw_pins = int(dut.pc.value), int(dut.pins.value)
        assert (hw_pc, hw_pins) == (model_pc, model_pins), (
            f"clock {clock_number}: hardware pc={hw_pc} pins={hw_pins}, "
            f"model pc={model_pc} pins={model_pins}"
        )
        if dut.tick.value == 1:                  # a step happens at the next rising edge
            model_pc, model_pins = model_step(model_pc, model_pins)
    dut._log.info("200 clocks: hardware matched the model every clock")