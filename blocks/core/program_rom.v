`default_nettype none

// Program memory (ROM): a UART transmitter with a loop, as 16-bit machine code.
//
// Instruction layout (16 bits):
//   [15:13] opcode   [12:10] delay   [9:0] operands
//   JMP a       [d] : 000 ddd 000 0 aaaaaa     go to line a (always)
//   JMP X--, a  [d] : 000 ddd 001 0 aaaaaa     if X != 0 go to line a; X = X - 1 either way
//   OUT pins, 1 [d] : 011 ddd 000 00 00001     pin 0 = bit at the OSR's exit, then shift
//   PULL        [d] : 100 ddd 0000000000       load the next byte into the OSR
//   SET pins, v [d] : 110 ddd 000 00 vvvvv     pins = v
//   SET X, v    [d] : 110 ddd 001 00 vvvvv     X = v
// An instruction lasts (1 + delay) ticks. One UART bit = 8 ticks.
module program_rom (
    input  wire [5:0]  addr,    // which line (from the program counter)
    output reg  [15:0] instr    // the instruction on that line
);

  always @(*) begin
    case (addr)
      6'd0:    instr = 16'b110_111_000_00_00001;   // SET pins, 1 [7]   idle: line high
      6'd1:    instr = 16'b100_000_0000000000;     // PULL              get the byte to send
      6'd2:    instr = 16'b110_000_001_00_00111;   // SET X, 7          8 bits to send (7..0)
      6'd3:    instr = 16'b110_111_000_00_00000;   // SET pins, 0 [7]   start bit
      6'd4:    instr = 16'b011_110_000_00_00001;   // OUT pins, 1 [6]   one data bit: 7 ticks...
      6'd5:    instr = 16'b000_000_001_0_000100;   // JMP X--, 4        ...+1 tick = 8; repeat while X != 0
      6'd6:    instr = 16'b110_111_000_00_00001;   // SET pins, 1 [7]   stop bit
      6'd7:    instr = 16'b000_000_000_0_000000;   // JMP 0             next byte
      default: instr = 16'b000_000_000_0_000000;   // empty lines: JMP 0 (safe)
    endcase
  end

endmodule