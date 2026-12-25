`default_nettype none

// Program memory (ROM): a UART echo - receive a byte on rx, hand it to the host,
// then send the byte the host gives back on tx. 16-bit machine code.
//
// Instruction layout (16 bits):
//   [15:13] opcode   [12:10] delay   [9:0] operands
//   JMP a       [d] : 000 ddd 000 0 aaaaaa     go to line a (always)
//   JMP X--, a  [d] : 000 ddd 001 0 aaaaaa     if X != 0 go to line a; X = X - 1 either way
//   WAIT v      [d] : 001 ddd 000 00 0000v     stay here until the rx pin == v
//   IN pins, 1  [d] : 010 ddd 000 00 00001     shift the rx pin's bit into the ISR
//   OUT pins, 1 [d] : 011 ddd 000 00 00001     pin 0 = bit at the OSR's exit, then shift
//   PULL        [d] : 100 ddd 000 0000000      load the next byte to send into the OSR
//   PUSH        [d] : 100 ddd 001 0000000      hand the ISR's byte to the host
//   SET pins, v [d] : 110 ddd 000 00 vvvvv     pins = v
//   SET X, v    [d] : 110 ddd 001 00 vvvvv     X = v
// An instruction lasts (1 + delay) ticks. One UART bit = 8 ticks.
module program_rom (
    input  wire [5:0]  addr,    // which line (from the program counter)
    output reg  [15:0] instr    // the instruction on that line
);

  always @(*) begin
    case (addr)
      // ---- receive one byte ----
      6'd0:    instr = 16'b110_000_000_00_00001;   // SET pins, 1        tx idle (high)
      6'd1:    instr = 16'b001_000_000_00_00000;   // WAIT 0             wait for the start bit
      6'd2:    instr = 16'b110_111_001_00_00111;   // SET X, 7 [7]       8 bits; 8 ticks...
      6'd3:    instr = 16'b000_010_000_0_000100;   // JMP 4 [2]          ...+3 ticks: now mid-bit 0
      6'd4:    instr = 16'b010_000_000_00_00001;   // IN pins, 1         sample one bit
      6'd5:    instr = 16'b000_110_001_0_000100;   // JMP X--, 4 [6]     1 + 7 = 8 ticks per bit
      6'd6:    instr = 16'b100_000_001_0000000;    // PUSH               byte -> host
      // ---- send one byte ----
      6'd7:    instr = 16'b100_000_000_0000000;    // PULL               host's byte -> OSR
      6'd8:    instr = 16'b110_000_001_00_00111;   // SET X, 7           8 bits to send
      6'd9:    instr = 16'b110_111_000_00_00000;   // SET pins, 0 [7]    start bit
      6'd10:   instr = 16'b011_110_000_00_00001;   // OUT pins, 1 [6]    one data bit: 7 ticks...
      6'd11:   instr = 16'b000_000_001_0_001010;   // JMP X--, 10        ...+1 tick = 8
      6'd12:   instr = 16'b110_111_000_00_00001;   // SET pins, 1 [7]    stop bit
      6'd13:   instr = 16'b000_000_000_0_000001;   // JMP 1              wait for the next byte
      default: instr = 16'b000_000_000_0_000000;   // empty lines: JMP 0 (safe)
    endcase
  end

endmodule