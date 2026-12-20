`default_nettype none

// Program memory (ROM): the program, as 16-bit machine code.
//
// Instruction layout (16 bits):
//   [15:13] opcode   [12:10] delay   [9:0] operands
//   SET pins, v [d] : opcode 110, delay d, operands [9:7] = 000 (pins), [4:0] = v
//   JMP a       [d] : opcode 000, delay d, operands [9:7] = 000 (always), [5:0] = a
// An instruction lasts (1 + delay) ticks.
module program_rom (
    input  wire [5:0]  addr,    // which line (from the program counter)
    output reg  [15:0] instr    // the instruction on that line
);

  always @(*) begin
    case (addr)
      //                   op  dly dst      value
      6'd0:    instr = 16'b110_011_000_00_00001;   // SET pins, 1 [3]  LED on for 4 ticks
      6'd1:    instr = 16'b110_001_000_00_00000;   // SET pins, 0 [1]  LED off: 2 ticks here...
      //                   op  dly cnd    addr
      6'd2:    instr = 16'b000_000_000_0_000000;   // JMP 0            ...plus 1 tick here = 3 off
      default: instr = 16'b000_000_000_0_000000;   // empty lines: JMP 0 (safe)
    endcase
  end

endmodule