`default_nettype none

// Program memory, version 0: a read-only list of instructions (a ROM).
// The program is written in directly as 16-bit numbers ("machine code").
// Later the host will load programs instead, and an assembler will make the numbers.
//
// Instruction layout (16 bits):
//   [15:13] opcode   [12:10] delay   [9:0] operands
//   SET pins, v : opcode 110, operands [9:7] = 000 (pins), [4:0] = v
//   JMP a       : opcode 000, operands [9:7] = 000 (always), [5:0] = a
module program_rom (
    input  wire [5:0]  addr,    // which line (from the program counter)
    output reg  [15:0] instr    // the instruction on that line
);

  always @(*) begin
    case (addr)
      //                   op  dly dst      value
      6'd0:    instr = 16'b110_000_000_00_00001;   // SET pins, 1   (LED on)
      6'd1:    instr = 16'b110_000_000_00_00000;   // SET pins, 0   (LED off)
      //                   op  dly cnd    addr
      6'd2:    instr = 16'b000_000_000_0_000000;   // JMP 0         (repeat forever)
      default: instr = 16'b000_000_000_0_000000;   // empty lines: JMP 0 (safe)
    endcase
  end

endmodule