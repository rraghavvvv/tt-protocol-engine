`default_nettype none

// Program memory (ROM): a UART transmitter, as 16-bit machine code.
//
// Instruction layout (16 bits):
//   [15:13] opcode   [12:10] delay   [9:0] operands
//   JMP a       [d] : 000 ddd 000 0 aaaaaa     go to line a
//   OUT pins, 1 [d] : 011 ddd 000 00 00001     pin 0 = bit at the OSR's exit, then shift
//   PULL        [d] : 100 ddd 0000000000       load the next byte into the OSR
//   SET pins, v [d] : 110 ddd 000 00 vvvvv     pins = v
// An instruction lasts (1 + delay) ticks. With [7], one instruction = 8 ticks = one UART bit.
module program_rom (
    input  wire [5:0]  addr,    // which line (from the program counter)
    output reg  [15:0] instr    // the instruction on that line
);

  always @(*) begin
    case (addr)
      6'd0:    instr = 16'b110_111_000_00_00001;   // SET pins, 1 [7]   idle: line high
      6'd1:    instr = 16'b100_000_0000000000;     // PULL              get the byte to send
      6'd2:    instr = 16'b110_111_000_00_00000;   // SET pins, 0 [7]   start bit
      6'd3:    instr = 16'b011_111_000_00_00001;   // OUT pins, 1 [7]   data bit 0
      6'd4:    instr = 16'b011_111_000_00_00001;   // OUT pins, 1 [7]   data bit 1
      6'd5:    instr = 16'b011_111_000_00_00001;   // OUT pins, 1 [7]   data bit 2
      6'd6:    instr = 16'b011_111_000_00_00001;   // OUT pins, 1 [7]   data bit 3
      6'd7:    instr = 16'b011_111_000_00_00001;   // OUT pins, 1 [7]   data bit 4
      6'd8:    instr = 16'b011_111_000_00_00001;   // OUT pins, 1 [7]   data bit 5
      6'd9:    instr = 16'b011_111_000_00_00001;   // OUT pins, 1 [7]   data bit 6
      6'd10:   instr = 16'b011_111_000_00_00001;   // OUT pins, 1 [7]   data bit 7
      6'd11:   instr = 16'b110_111_000_00_00001;   // SET pins, 1 [7]   stop bit
      6'd12:   instr = 16'b000_000_000_0_000000;   // JMP 0             next byte
      default: instr = 16'b000_000_000_0_000000;   // empty lines: JMP 0 (safe)
    endcase
  end

endmodule