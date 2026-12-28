`default_nettype none

// State machine (SM): one little processor that runs one program.
// It is everything the old core had except the clock divider and the program memory:
//   delay counter -> program counter -> decoder -> X, OSR, ISR, pins.
// The chip uses two of these (one receives, one sends) so it can listen and talk at once.
// PULL takes a byte from a FIFO and PUSH puts one into a FIFO; both WAIT (stall) if they can't.
module state_machine (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        tick,         // from the shared clock divider
    input  wire [5:0]  start_addr,   // the line this machine's program starts on
    output wire [5:0]  pc,           // which line it wants...
    input  wire [15:0] instr,        // ...and the instruction on that line
    input  wire        pin_in,       // the input pin (read by WAIT and IN)
    output reg  [4:0]  pins,         // the output pins (written by SET and OUT)
    // PULL side: a FIFO that gives this machine bytes
    input  wire [7:0]  pull_data,    // the FIFO's front byte
    input  wire        pull_empty,   // 1 = nothing to pull: PULL must wait
    output wire        pull,         // 1 for one clock: "I took the front byte"
    // PUSH side: a FIFO that takes bytes from this machine
    output wire [7:0]  push_data,    // the byte to push (the ISR)
    input  wire        push_full,    // 1 = no room: PUSH must wait
    output wire        push          // 1 for one clock: "store push_data"
);

  localparam OP_JMP  = 3'b000;
  localparam OP_WAIT = 3'b001;
  localparam OP_IN   = 3'b010;
  localparam OP_OUT  = 3'b011;
  localparam OP_PP   = 3'b100;     // PUSH or PULL
  localparam OP_SET  = 3'b110;

  localparam DEST_PINS   = 3'b000;   // SET's target, bits [9:7]
  localparam DEST_X      = 3'b001;
  localparam COND_ALWAYS = 3'b000;   // JMP's condition, bits [9:7]
  localparam COND_X_DEC  = 3'b001;
  localparam PP_PULL     = 3'b000;   // PUSH/PULL's choice, bits [9:7]
  localparam PP_PUSH     = 3'b001;

  wire        execute;   // delay counter: first tick of this instruction -> do it
  wire        advance;   // delay counter: last tick of this instruction  -> move on
  wire        osr_bit;   // output shift register: the bit at its exit
  wire [7:0]  isr;       // input shift register: the bits received so far
  reg  [7:0]  x;         // the X register: a counter for loops

  // ---- decoder: split the instruction into its fields ----
  wire [2:0] opcode    = instr[15:13];
  wire [2:0] delay     = instr[12:10];
  wire [2:0] target    = instr[9:7];   // SET: where to write. JMP: the condition. PUSH/PULL: which.
  wire [5:0] jmp_addr  = instr[5:0];
  wire [4:0] set_value = instr[4:0];
  wire       is_jmp    = (opcode == OP_JMP);
  wire       is_wait   = (opcode == OP_WAIT);
  wire       is_in     = (opcode == OP_IN);
  wire       is_out    = (opcode == OP_OUT);
  wire       is_pull   = (opcode == OP_PP) && (target == PP_PULL);
  wire       is_push   = (opcode == OP_PP) && (target == PP_PUSH);
  wire       is_set    = (opcode == OP_SET);

  // ---- jump decision ----
  wire jump_taken = is_jmp && ((target == COND_ALWAYS) ||
                               (target == COND_X_DEC && x != 8'd0));

  // ---- stall: freeze this instruction until it is allowed to happen ----
  wire stalled = (is_wait && (pin_in != set_value[0]))   // WAIT: pin not there yet
              || (is_pull && pull_empty)                 // PULL: nothing to take
              || (is_push && push_full);                 // PUSH: no room

  // ---- the blocks ----
  delay_counter u_delay (
      .clk(clk), .rst_n(rst_n), .tick(tick && !stalled), .delay(delay),
      .execute(execute), .advance(advance)
  );

  program_counter u_pc (
      .clk(clk), .rst_n(rst_n), .start_addr(start_addr),
      .step(advance), .jump(jump_taken), .jump_addr(jmp_addr),
      .pc(pc)
  );

  output_shift u_osr (
      .clk(clk), .rst_n(rst_n),
      .load(pull),                  // PULL: take in the FIFO's front byte
      .load_data(pull_data),
      .shift(execute && is_out),    // OUT: step everyone right
      .out_bit(osr_bit)
  );

  input_shift u_isr (
      .clk(clk), .rst_n(rst_n),
      .shift(execute && is_in),     // IN: take one bit from the input pin
      .in_bit(pin_in),
      .isr(isr)
  );

  // ---- FIFO handshakes: one-clock pulses, only when the instruction really runs ----
  assign pull      = execute && is_pull;
  assign push      = execute && is_push;
  assign push_data = isr;

  // ---- SET and OUT drive the pins ----
  always @(posedge clk) begin
    if (!rst_n)
      pins <= 5'd0;
    else if (execute && is_set && target == DEST_PINS)
      pins <= set_value;
    else if (execute && is_out)
      pins[0] <= osr_bit;
  end

  // ---- the X register ----
  always @(posedge clk) begin
    if (!rst_n)
      x <= 8'd0;
    else if (execute && is_set && target == DEST_X)
      x <= {3'b000, set_value};
    else if (advance && is_jmp && target == COND_X_DEC)
      x <= x - 8'd1;
  end

endmodule