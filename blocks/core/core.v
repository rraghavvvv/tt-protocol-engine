`default_nettype none

// The core: clock divider -> delay counter -> program counter -> program memory -> decoder,
// plus the output shift register (OSR) for sending bytes bit by bit,
// plus the X register, a counter that programs use for loops,
// plus the input shift register (ISR) for receiving bytes bit by bit.
// Instructions so far: JMP (always / X--), WAIT, IN, OUT, PUSH, PULL, SET (pins / X).
module core (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [15:0] divisor,   // one tick every N clocks
    input  wire [7:0]  tx_data,   // the byte PULL takes in (a stand-in for the TX FIFO, for now)
    input  wire        rx,        // the UART receive line (an input pin)
    output reg  [7:0]  rx_data,   // the byte PUSH hands out (a stand-in for the RX FIFO, for now)
    output reg         rx_valid,  // 1 for one clock when PUSH puts a new byte in rx_data
    output reg  [4:0]  pins,      // the output pins
    output wire        tx         // pin 0, given its own name: the UART transmit line
);

  localparam OP_JMP  = 3'b000;
  localparam OP_WAIT = 3'b001;
  localparam OP_IN   = 3'b010;
  localparam OP_OUT  = 3'b011;
  localparam OP_PP   = 3'b100;   // PUSH or PULL
  localparam OP_SET  = 3'b110;

  localparam DEST_PINS   = 3'b000;   // SET's target, bits [9:7]
  localparam DEST_X      = 3'b001;
  localparam COND_ALWAYS = 3'b000;   // JMP's condition, bits [9:7]
  localparam COND_X_DEC  = 3'b001;
  localparam PP_PULL     = 3'b000;   // PUSH/PULL's choice, bits [9:7]
  localparam PP_PUSH     = 3'b001;

  // ---- wires between the blocks ----
  wire        tick;      // clock divider: "a tick happens now"
  wire        execute;   // delay counter: first tick of this instruction -> do it
  wire        advance;   // delay counter: last tick of this instruction  -> move on
  wire [5:0]  pc;        // program counter: current line
  wire [15:0] instr;     // program memory: the instruction on that line
  wire        osr_bit;   // output shift register: the bit at its exit
  reg  [7:0]  x;         // the X register: a counter for loops
  wire [7:0]  isr;       // input shift register: the bits received so far

  // ---- decoder: split the instruction into its fields ----
  wire [2:0] opcode    = instr[15:13];
  wire [2:0] delay     = instr[12:10];
  wire [5:0] jmp_addr  = instr[5:0];
  wire [4:0] set_value = instr[4:0];
  wire [2:0] target    = instr[9:7];   // SET: where to write.  JMP: the condition.
  wire       is_jmp    = (opcode == OP_JMP);
  wire       is_wait   = (opcode == OP_WAIT);
  wire       is_in     = (opcode == OP_IN);
  wire       is_out    = (opcode == OP_OUT);
  wire       is_pull   = (opcode == OP_PP) && (target == PP_PULL);
  wire       is_push   = (opcode == OP_PP) && (target == PP_PUSH);
  wire       is_set    = (opcode == OP_SET);

  // ---- jump decision: does this JMP actually jump? ----
  wire jump_taken = is_jmp && ((target == COND_ALWAYS) ||
                               (target == COND_X_DEC && x != 8'd0));

  // ---- WAIT: freeze the instruction until the rx pin has the value we want ----
  wire stalled = is_wait && (rx != set_value[0]);

  // ---- the blocks ----
  clk_div u_div (
      .clk(clk), .rst_n(rst_n), .divisor(divisor), .tick(tick)
  );

  delay_counter u_delay (
      .clk(clk), .rst_n(rst_n), .tick(tick && !stalled), .delay(delay),   // no ticks while WAIT is waiting
      .execute(execute), .advance(advance)
  );

  program_counter u_pc (
      .clk(clk), .rst_n(rst_n),
      .step(advance),         // move only when the instruction is finished
      .jump(jump_taken),      // jump only if the condition is true
      .jump_addr(jmp_addr),
      .pc(pc)
  );

  program_rom u_rom (
      .addr(pc), .instr(instr)
  );

  output_shift u_osr (
      .clk(clk), .rst_n(rst_n),
      .load(execute && is_pull),    // PULL: take in the next byte
      .load_data(tx_data),
      .shift(execute && is_out),    // OUT: after using the exit bit, step everyone right
      .out_bit(osr_bit)
  );

  input_shift u_isr (
      .clk(clk), .rst_n(rst_n),
      .shift(execute && is_in),     // IN: take one bit from the rx pin
      .in_bit(rx),
      .isr(isr)
  );

  // ---- execute SET and OUT once, on the instruction's first tick ----
  always @(posedge clk) begin
    if (!rst_n)
      pins <= 5'd0;
    else if (execute && is_set && target == DEST_PINS)
      pins <= set_value;          // SET pins: all five pins
    else if (execute && is_out)
      pins[0] <= osr_bit;         // OUT: only pin 0 gets the bit at the OSR's exit
  end

  assign tx = pins[0];

  // ---- the X register ----
  always @(posedge clk) begin
    if (!rst_n)
      x <= 8'd0;
    else if (execute && is_set && target == DEST_X)
      x <= {3'b000, set_value};   // SET X, v: load the counter (5-bit value, padded to 8 bits)
    else if (advance && is_jmp && target == COND_X_DEC)
      x <= x - 8'd1;              // JMP X--: count down when the instruction finishes
  end

  // ---- PUSH: hand the received byte to the host ----
  always @(posedge clk) begin
    if (!rst_n) begin
      rx_data  <= 8'd0;
      rx_valid <= 1'b0;
    end else begin
      rx_valid <= 1'b0;             // normally 0...
      if (execute && is_push) begin
        rx_data  <= isr;            // ...copy the byte out
        rx_valid <= 1'b1;           // ...and flag it for exactly one clock
      end
    end
  end

endmodule