import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge

# The same program as program_rom.v. Must match it exactly.
PROGRAM = [
    0b110_011_000_00_00001,   # SET pins, 1 [3]
    0b110_001_000_00_00000,   # SET pins, 0 [1]
    0b000_000_000_0_000000,   # JMP 0
]


class Model:
    """Reference model of the core: what should happen on each tick."""

    def __init__(self):
        self.pc, self.pins, self.left = 0, 0, 0

    def tick(self):
        instr = PROGRAM[self.pc] if self.pc < len(PROGRAM) else 0   # empty = JMP 0
        opcode = instr >> 13
        delay = (instr >> 10) & 0b111

        first = self.left == 0
        if first and opcode == 0b110:                 # SET runs once, on the first tick
            self.pins = instr & 0b11111

        if first:
            finished = delay == 0
            self.left = delay
        else:
            finished = self.left == 1
            self.left -= 1

        if finished:                                  # last tick: move the PC
            self.pc = (instr & 0b111111) if opcode == 0b000 else (self.pc + 1) % 64


async def start(dut, divisor):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())  # 50 MHz
    dut.divisor.value = divisor
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 3)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1


@cocotb.test()
async def blink_with_delays(dut):
    """divisor 2: LED on for 4 ticks = 8 clocks, off for 2 + 1 ticks = 6 clocks."""
    await start(dut, divisor=2)
    samples = []
    for _ in range(100):
        await FallingEdge(dut.clk)
        samples.append(int(dut.pins.value))

    runs = []
    for v in samples:
        if runs and runs[-1][0] == v:
            runs[-1][1] += 1
        else:
            runs.append([v, 1])
    full_runs = runs[1:-1]                       # first and last may be cut off
    dut._log.info(f"(value, clocks) runs: {full_runs}")
    assert len(full_runs) >= 8, f"the LED hardly blinked: runs = {runs}"
    for value, length in full_runs:
        expected = 8 if value == 1 else 6
        assert length == expected, f"pins={value} lasted {length} clocks, expected {expected}"
    dut._log.info("blink with delays correct: on 8 clocks, off 6 clocks")


@cocotb.test()
async def lockstep_with_model(dut):
    """Every clock, the hardware's PC and pins must equal the model's."""
    await start(dut, divisor=3)
    model = Model()
    for clock_number in range(300):
        await FallingEdge(dut.clk)
        hw = (int(dut.pc.value), int(dut.pins.value))
        assert hw == (model.pc, model.pins), (
            f"clock {clock_number}: hardware (pc, pins) = {hw}, model = {(model.pc, model.pins)}"
        )
        if dut.tick.value == 1:                  # a tick is about to happen at the next edge
            model.tick()
    dut._log.info("300 clocks: hardware matched the model every clock")