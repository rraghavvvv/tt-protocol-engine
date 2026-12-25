`default_nettype none

// The core: one clock divider, one program memory, two state machines and two FIFOs.
//
//   host --write--> [TX FIFO] --PULL--> state machine 1 (send)    --> tx pin
//   rx pin --> state machine 0 (receive) --PUSH--> [RX FIFO] --read--> host
//
// Each state machine runs its own program, so the chip listens and talks at the same time.
module core (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [15:0] divisor,        // one tick every N clocks (shared by both machines)
    // the pins
    input  wire        rx,             // UART receive line
    output wire        tx,             // UART transmit line
    // the host's side of the TX FIFO
    input  wire        tx_write,       // 1 = add tx_write_data to the TX FIFO this clock
    input  wire [7:0]  tx_write_data,
    output wire        tx_full,        // 1 = TX FIFO has no room
    // the host's side of the RX FIFO
    input  wire        rx_read,        // 1 = remove the front byte of the RX FIFO this clock
    output wire [7:0]  rx_read_data,   // the RX FIFO's front byte
    output wire        rx_empty        // 1 = nothing received yet
);

  localparam RX_START = 6'd0;    // where each program begins in the memory
  localparam TX_START = 6'd16;

  wire        tick;

  wire [5:0]  rx_pc,    tx_pc;       // each machine's current line
  wire [15:0] rx_instr, tx_instr;    // ...and the instruction on it
  wire [4:0]  rx_pins,  tx_pins;     // each machine's output pins

  wire        rx_push;               // receive machine -> RX FIFO
  wire [7:0]  rx_push_data;
  wire        rx_fifo_full;

  wire        tx_pull;               // TX FIFO -> send machine
  wire [7:0]  tx_pull_data;
  wire        tx_fifo_empty;

  clk_div u_div (
      .clk(clk), .rst_n(rst_n), .divisor(divisor), .tick(tick)
  );

  // One memory, read in two places at once: a copy of the ROM per machine.
  program_rom u_rom_rx (.addr(rx_pc), .instr(rx_instr));
  program_rom u_rom_tx (.addr(tx_pc), .instr(tx_instr));

  // ---- state machine 0: receive ----
  state_machine u_sm_rx (
      .clk(clk), .rst_n(rst_n), .tick(tick), .start_addr(RX_START),
      .pc(rx_pc), .instr(rx_instr),
      .pin_in(rx), .pins(rx_pins),
      .pull_data(8'd0), .pull_empty(1'b1), .pull(),               // never PULLs
      .push_data(rx_push_data), .push_full(rx_fifo_full), .push(rx_push)
  );

  fifo u_rx_fifo (
      .clk(clk), .rst_n(rst_n),
      .write(rx_push), .write_data(rx_push_data),
      .read(rx_read), .read_data(rx_read_data),
      .empty(rx_empty), .full(rx_fifo_full)
  );

  // ---- state machine 1: send ----
  fifo u_tx_fifo (
      .clk(clk), .rst_n(rst_n),
      .write(tx_write), .write_data(tx_write_data),
      .read(tx_pull), .read_data(tx_pull_data),
      .empty(tx_fifo_empty), .full(tx_full)
  );

  state_machine u_sm_tx (
      .clk(clk), .rst_n(rst_n), .tick(tick), .start_addr(TX_START),
      .pc(tx_pc), .instr(tx_instr),
      .pin_in(1'b1), .pins(tx_pins),                              // never reads a pin
      .pull_data(tx_pull_data), .pull_empty(tx_fifo_empty), .pull(tx_pull),
      .push_data(), .push_full(1'b1), .push()                     // never PUSHes
  );

  assign tx = tx_pins[0];

endmodule