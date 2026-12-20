`default_nettype none

// The core: clock divider -> delay counter -> program counter -> program memory -> decoder.
// Instructions so far: SET and JMP, each with a delay field.
module core (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [15:0] divisor,   // one tick every N clocks
    output reg  [4:0]  pins       // the outputs that SET controls
);

  localparam OP_JMP = 3'b000;
  localparam OP_SET = 3'b110;

  // ---- wires between the blocks ----
  wire        tick;      // clock divider: "a tick happens now"
  wire        execute;   // delay counter: first tick of this instruction -> do it
  wire        advance;   // delay counter: last tick of this instruction  -> move on
  wire [5:0]  pc;        // program counter: current line
  wire [15:0] instr;     // program memory: the instruction on that line

  // ---- decoder: split the instruction into its fields ----
  wire [2:0] opcode    = instr[15:13];
  wire [2:0] delay     = instr[12:10];
  wire [5:0] jmp_addr  = instr[5:0];
  wire [4:0] set_value = instr[4:0];
  wire       is_jmp    = (opcode == OP_JMP);
  wire       is_set    = (opcode == OP_SET);

  // ---- the blocks ----
  clk_div u_div (
      .clk(clk), .rst_n(rst_n), .divisor(divisor), .tick(tick)
  );

  delay_counter u_delay (
      .clk(clk), .rst_n(rst_n), .tick(tick), .delay(delay),
      .execute(execute), .advance(advance)
  );

  program_counter u_pc (
      .clk(clk), .rst_n(rst_n),
      .step(advance),                    // move only when the instruction is finished
      .jump(is_jmp),
      .jump_addr(jmp_addr),
      .pc(pc)
  );

  program_rom u_rom (
      .addr(pc), .instr(instr)
  );

  // ---- execute SET once, on the instruction's first tick ----
  always @(posedge clk) begin
    if (!rst_n)
      pins <= 5'd0;
    else if (execute && is_set)
      pins <= set_value;
  end

endmodule