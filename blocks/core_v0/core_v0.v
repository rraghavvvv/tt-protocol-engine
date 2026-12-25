`default_nettype none

// Core version 0: the first time the chip runs a program.
// Clock divider -> program counter -> program memory -> decoder -> pins.
// Understands two instructions: SET (set the pins) and JMP (jump).
module core_v0 (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [15:0] divisor,   // speed: one instruction every N clocks
    output reg  [4:0]  pins       // the outputs that SET controls
);

  localparam OP_JMP = 3'b000;
  localparam OP_SET = 3'b110;

  // ---- wires that connect the blocks ----
  wire        tick;    // from the clock divider: "take a step now"
  wire [5:0]  pc;      // from the program counter: current line
  wire [15:0] instr;   // from program memory: the instruction on that line

  // ---- the blocks you already built ----
  clk_div u_div (
      .clk(clk), .rst_n(rst_n), .divisor(divisor), .tick(tick)
  );

  program_rom u_rom (
      .addr(pc), .instr(instr)
  );

  // ---- the decoder: split the instruction into its fields ----
  wire [2:0] opcode    = instr[15:13];
  wire [5:0] jmp_addr  = instr[5:0];
  wire [4:0] set_value = instr[4:0];
  wire       is_jmp    = (opcode == OP_JMP);
  wire       is_set    = (opcode == OP_SET);

  program_counter u_pc (
      .clk(clk), .rst_n(rst_n),
      .start_addr(6'd0),      // this program starts on line 0
      .step(tick),            // move only on the divider's tick
      .jump(is_jmp),          // JMP: go to jmp_addr instead of the next line
      .jump_addr(jmp_addr),
      .pc(pc)
  );

  // ---- execute SET: change the pins on the same tick the PC moves on ----
  always @(posedge clk) begin
    if (!rst_n)
      pins <= 5'd0;
    else if (tick && is_set)
      pins <= set_value;
  end

endmodule