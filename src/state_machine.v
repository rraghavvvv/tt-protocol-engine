`default_nettype none

// State machine (SM): one little processor that runs one program.
//   delay counter -> program counter -> decoder -> X, OSR, ISR, pins.
// The chip has two of these, so it can listen and talk at the same time.
// PULL takes a byte from a FIFO and PUSH puts one into a FIFO; both wait (stall) if they can't.
//
// Pins: every machine sees 8 pins, numbered 0-7 RELATIVE to its own "pin base"
// (the pin unit turns them into real chip pins). For each pin the machine has
//   a value     (pins_out) : what it drives when it drives
//   a direction (pins_oe)  : 1 = drive the pin, 0 = let go (input / pulled up)
// Open drain (I2C, 1-Wire): keep the value at 0 and change only the direction.
module state_machine (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        tick,         // from the shared clock divider
    input  wire [5:0]  start_addr,   // the line this machine's program starts on
    input  wire        msb_first,    // shift order for OUT and IN: 0 = bit 0 first (UART), 1 = bit 7 first (SPI, I2C)
    input  wire [2:0]  jmp_pin,      // the pin that JMP PIN / JMP !PIN look at (0-7, relative)
    output wire [5:0]  pc,           // which line it wants...
    input  wire [15:0] instr,        // ...and the instruction on that line
    input  wire [7:0]  pins_in,      // the 8 pins as they are now (read by WAIT and IN)
    output reg  [7:0]  pins_out,     // pin values  (written by SET pins / OUT pins)
    output reg  [7:0]  pins_oe,      // pin directions, 1 = drive (SET pindirs / OUT pindirs)
    // PULL side: a FIFO that gives this machine bytes
    input  wire [7:0]  pull_data,    // the FIFO's front byte
    input  wire        pull_empty,   // 1 = nothing to pull: PULL must wait
    output wire        pull,         // 1 for one clock: "I took the front byte"
    // PUSH side: a FIFO that takes bytes from this machine
    output wire [7:0]  push_data,    // the byte to push (the ISR)
    input  wire        push_full,    // 1 = no room: PUSH must wait
    output wire        push,         // 1 for one clock: "store push_data"
    // CRC unit
    input  wire [15:0] crc_value,    // the checksum so far (for PUSH CRC / PULL CRC)
    input  wire        crc_from_in,  // 1 = feed the CRC with the bits IN reads, 0 = with the bits OUT sends
    output wire        crc_feed,     // 1 for one clock: "take crc_bit"
    output wire        crc_bit,
    output wire        crc_restart   // 1 for one clock: SET CRC (start again from the start value)
);

  localparam OP_JMP  = 3'b000;
  localparam OP_WAIT = 3'b001;
  localparam OP_IN   = 3'b010;
  localparam OP_OUT  = 3'b011;
  localparam OP_PP   = 3'b100;     // PUSH or PULL
  localparam OP_SET  = 3'b110;
  localparam OP_MEAS = 3'b111;     // MEASURE

  localparam DEST_PINS    = 3'b000;  // SET / OUT target, bits [9:7]
  localparam DEST_X       = 3'b001;  // SET only
  localparam DEST_PINDIRS = 3'b010;  // SET: pindirs.  (OUT uses 001 for pindirs, see below)
  localparam DEST_PIN     = 3'b011;  // SET: ONE pin's value     (pin in [6:4], value in bit 0)
  localparam DEST_PINDIR  = 3'b100;  // SET: ONE pin's direction (pin in [6:4], value in bit 0)
  localparam DEST_CRC     = 3'b101;  // SET CRC: restart the CRC from its start value
  localparam OUT_PINDIRS  = 3'b001;
  localparam COND_ALWAYS  = 3'b000;  // JMP's condition, bits [9:7]
  localparam COND_X_DEC   = 3'b001;  //   X != 0 (then X = X - 1)
  localparam COND_PIN     = 3'b010;  //   the JMP pin is 1
  localparam COND_TX_DATA = 3'b011;  //   the TX FIFO has a byte waiting (a PULL would not wait)
  localparam COND_NOT_PIN = 3'b100;  //   the JMP pin is 0
  localparam PP_PULL      = 3'b000;  // PUSH/PULL's choice, bits [9:7]
  localparam PP_PUSH      = 3'b001;  //   push the ISR
  localparam PP_PUSH_MLO  = 3'b010;  //   push the last MEASURE result, low byte
  localparam PP_PUSH_MHI  = 3'b011;  //   push the last MEASURE result, high byte
  localparam PP_PUSH_CLO  = 3'b100;  //   push the CRC, low byte
  localparam PP_PUSH_CHI  = 3'b101;  //   push the CRC, high byte
  localparam PP_PULL_CLO  = 3'b110;  //   load the OSR with the CRC's low byte  (so OUT can send it)
  localparam PP_PULL_CHI  = 3'b111;  //   load the OSR with the CRC's high byte

  wire        execute;   // delay counter: first tick of this instruction -> do it
  wire        advance;   // delay counter: last tick of this instruction  -> move on
  wire        osr_bit;   // output shift register: the bit at its exit
  wire [7:0]  isr;       // input shift register: the bits received so far
  reg  [7:0]  x;         // the X register: a counter for loops
  reg  [15:0] count;     // MEASURE: counting now
  reg  [15:0] measured;  // MEASURE: the last finished measurement
  reg         osr_is_crc;// 1 = the OSR holds CRC bits (sending them must not change the CRC)

  // ---- decoder: split the instruction into its fields ----
  wire [2:0] opcode    = instr[15:13];
  wire [2:0] delay     = instr[12:10];
  wire [2:0] target    = instr[9:7];   // SET/OUT: where to write. JMP: the condition. PUSH/PULL: which.
  wire [2:0] pin_sel   = instr[6:4];   // WAIT / IN / OUT: which pin (0-7, relative)
  wire [5:0] jmp_addr  = instr[5:0];
  wire [4:0] set_value = instr[4:0];
  wire       is_jmp    = (opcode == OP_JMP);
  wire       is_wait   = (opcode == OP_WAIT);
  wire       is_in     = (opcode == OP_IN);
  wire       is_out    = (opcode == OP_OUT);
  wire       is_pull   = (opcode == OP_PP) && (target == PP_PULL);
  wire       is_push   = (opcode == OP_PP) && (target == PP_PUSH || target == PP_PUSH_MLO || target == PP_PUSH_MHI
                                              || target == PP_PUSH_CLO || target == PP_PUSH_CHI);
  wire       is_pull_crc = (opcode == OP_PP) && (target == PP_PULL_CLO || target == PP_PULL_CHI);
  wire       is_meas   = (opcode == OP_MEAS);
  wire       is_set    = (opcode == OP_SET);

  wire pin_bit = pins_in[pin_sel];     // the pin that WAIT and IN look at

  // ---- jump decision ----
  wire jmp_pin_bit = pins_in[jmp_pin];
  wire jump_taken = is_jmp && ((target == COND_ALWAYS) ||
                               (target == COND_X_DEC   && x != 8'd0) ||
                               (target == COND_PIN     && jmp_pin_bit) ||
                               (target == COND_TX_DATA && !pull_empty) ||
                               (target == COND_NOT_PIN && !jmp_pin_bit));

  // ---- stall: freeze this instruction until it is allowed to happen ----
  wire stalled = (is_wait && (pin_bit != instr[0]))     // WAIT: pin not there yet
              || (is_pull && pull_empty)                // PULL: nothing to take
              || (is_push && push_full)                 // PUSH: no room
              || (is_meas && (pin_bit == instr[0]));    // MEASURE: pin still at v, keep counting

  // ---- the blocks ----
  // tick only while running: a switched-off machine (rst_n = 0) must not execute anything,
  // or its PUSH/PULL would still pulse and change the FIFOs (bug #9, found by the gate-level test)
  delay_counter u_delay (
      .clk(clk), .rst_n(rst_n), .tick(tick && rst_n && !stalled), .delay(delay),
      .execute(execute), .advance(advance)
  );

  program_counter u_pc (
      .clk(clk), .rst_n(rst_n), .start_addr(start_addr),
      .step(advance), .jump(jump_taken), .jump_addr(jmp_addr),
      .pc(pc)
  );

  output_shift u_osr (
      .clk(clk), .rst_n(rst_n), .msb_first(msb_first),
      .load(pull || (execute && is_pull_crc)),   // PULL: the FIFO's front byte. PULL CRC: a CRC byte
      .load_data(is_pull_crc ? (target == PP_PULL_CHI ? crc_value[15:8] : crc_value[7:0]) : pull_data),
      .shift(execute && is_out),    // OUT: step everyone right
      .out_bit(osr_bit)
  );

  input_shift u_isr (
      .clk(clk), .rst_n(rst_n), .msb_first(msb_first),
      .shift(execute && is_in),     // IN: take one bit from the chosen pin
      .in_bit(pin_bit),
      .isr(isr)
  );

  // ---- FIFO handshakes: one-clock pulses, only when the instruction really runs ----
  assign pull      = execute && is_pull;
  assign push      = execute && is_push;
  assign push_data = (target == PP_PUSH_MLO) ? measured[7:0]
                   : (target == PP_PUSH_MHI) ? measured[15:8]
                   : (target == PP_PUSH_CLO) ? crc_value[7:0]
                   : (target == PP_PUSH_CHI) ? crc_value[15:8]
                   : isr;

  // ---- CRC: hand the unit every bit this machine sends (OUT) or reads (IN) ----
  // While the OSR holds CRC bits (after PULL CRC), sending them must not change the CRC itself.
  assign crc_feed    = crc_from_in ? (execute && is_in) : (execute && is_out && !osr_is_crc);
  assign crc_bit     = crc_from_in ? pin_bit : osr_bit;
  assign crc_restart = execute && is_set && target == DEST_CRC;
  always @(posedge clk) begin
    if (!rst_n || pull)
      osr_is_crc <= 1'b0;
    else if (execute && is_pull_crc)
      osr_is_crc <= 1'b1;
  end

  // ---- MEASURE pin p, v: count ticks while pin p == v; when it changes, keep the count ----
  // The count starts at 0 when the machine arrives at MEASURE and stops at 65535 (no wrap).
  // PUSH MLO / PUSH MHI hand the result to the host. Uses: auto-baud, pulse widths, timeouts.
  always @(posedge clk) begin
    if (!rst_n || !is_meas || advance)
      count <= 16'd0;
    else if (tick && count != 16'hFFFF)
      count <= count + 16'd1;
  end
  always @(posedge clk) begin
    if (!rst_n)
      measured <= 16'd0;
    else if (execute && is_meas)
      measured <= count;
  end

  // ---- pin values: SET pins (pins 0-4 at once), SET pin (one pin), OUT pins (one pin) ----
  always @(posedge clk) begin
    if (!rst_n)
      pins_out <= 8'd0;
    else if (execute && is_set && target == DEST_PINS)
      pins_out[4:0] <= set_value;
    else if (execute && is_set && target == DEST_PIN)
      pins_out[pin_sel] <= instr[0];     // only this pin changes: a clock can toggle under data
    else if (execute && is_out && target == DEST_PINS)
      pins_out[pin_sel] <= osr_bit;
  end

  // ---- pin directions: SET pindirs (pins 0-4), SET pindir (one pin), OUT pindirs (one pin) ----
  // After reset every pin is an input: the chip never drives a pin until a program says so.
  always @(posedge clk) begin
    if (!rst_n)
      pins_oe <= 8'd0;
    else if (execute && is_set && target == DEST_PINDIRS)
      pins_oe[4:0] <= set_value;
    else if (execute && is_set && target == DEST_PINDIR)
      pins_oe[pin_sel] <= instr[0];
    else if (execute && is_out && target == OUT_PINDIRS)
      pins_oe[pin_sel] <= osr_bit;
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