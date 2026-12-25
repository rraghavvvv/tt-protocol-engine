`default_nettype none

// Program memory (ROM): two programs in one memory, as 16-bit machine code.
//   lines 0-6  : the RECEIVE program (state machine 0)
//   lines 16-23: the SEND program    (state machine 1)
//
// Instruction layout (16 bits):
//   [15:13] opcode   [12:10] delay   [9:0] operands
//   JMP a       [d] : 000 ddd 000 0 aaaaaa     go to line a (always)
//   JMP X--, a  [d] : 000 ddd 001 0 aaaaaa     if X != 0 go to line a; X = X - 1 either way
//   WAIT v      [d] : 001 ddd 000 00 0000v     stay here until the input pin == v
//   IN pins, 1  [d] : 010 ddd 000 00 00001     shift the input pin's bit into the ISR
//   OUT pins, 1 [d] : 011 ddd 000 00 00001     pin 0 = bit at the OSR's exit, then shift
//   PULL        [d] : 100 ddd 000 0000000      take the next byte from the FIFO (waits if empty)
//   PUSH        [d] : 100 ddd 001 0000000      put the ISR's byte into the FIFO (waits if full)
//   SET pins, v [d] : 110 ddd 000 00 vvvvv     pins = v
//   SET X, v    [d] : 110 ddd 001 00 vvvvv     X = v
// An instruction lasts (1 + delay) ticks. One UART bit = 8 ticks.
module program_rom (
    input  wire [5:0]  addr,    // which line (from a program counter)
    output reg  [15:0] instr    // the instruction on that line
);

  always @(*) begin
    case (addr)
      // ---- RECEIVE: rx pin -> RX FIFO ----
      6'd0:    instr = 16'b001_000_000_00_00000;   // WAIT 0             wait for the start bit
      6'd1:    instr = 16'b110_111_001_00_00111;   // SET X, 7 [7]       8 bits; 8 ticks...
      6'd2:    instr = 16'b000_010_000_0_000011;   // JMP 3 [2]          ...+3 ticks: now mid-bit 0
      6'd3:    instr = 16'b010_000_000_00_00001;   // IN pins, 1         sample one bit
      6'd4:    instr = 16'b000_110_001_0_000011;   // JMP X--, 3 [6]     1 + 7 = 8 ticks per bit
      6'd5:    instr = 16'b100_000_001_0000000;    // PUSH               byte -> RX FIFO
      6'd6:    instr = 16'b000_000_000_0_000000;   // JMP 0              wait for the next byte
      // ---- SEND: TX FIFO -> tx pin ----
      6'd16:   instr = 16'b110_000_000_00_00001;   // SET pins, 1        tx idle (high)
      6'd17:   instr = 16'b100_000_000_0000000;    // PULL               waits here until there's a byte
      6'd18:   instr = 16'b110_000_001_00_00111;   // SET X, 7           8 bits to send
      6'd19:   instr = 16'b110_111_000_00_00000;   // SET pins, 0 [7]    start bit
      6'd20:   instr = 16'b011_110_000_00_00001;   // OUT pins, 1 [6]    one data bit: 7 ticks...
      6'd21:   instr = 16'b000_000_001_0_010100;   // JMP X--, 20        ...+1 tick = 8
      6'd22:   instr = 16'b110_111_000_00_00001;   // SET pins, 1 [7]    stop bit
      6'd23:   instr = 16'b000_000_000_0_010001;   // JMP 17             next byte
      default: instr = 16'b000_000_000_0_000000;   // empty lines: JMP 0 (safe)
    endcase
  end

endmodule