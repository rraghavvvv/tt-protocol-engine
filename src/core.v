`default_nettype none

// The core: a reprogrammable protocol engine.
//
//   host --SPI--> [host interface] --writes--> program memory, config registers, TX FIFO
//                                  <--reads--- RX FIFO, status
//   state machine 0 (runs from start0): rx pin  --PUSH--> RX FIFO
//   state machine 1 (runs from start1): TX FIFO --PULL--> tx pin
//
// Nothing is baked in: the host loads the programs, sets the clock divider and starts the machines.
module core (
    input  wire clk,
    input  wire rst_n,
    // host SPI
    input  wire sclk,
    input  wire mosi,
    input  wire cs_n,
    output wire miso,
    // protocol pins (for now: one in, one out)
    input  wire rx,
    output wire tx
);

  // ---- from the host interface ----
  wire        prog_we;
  wire [5:0]  prog_addr;
  wire [15:0] prog_data;
  wire [1:0]  sm_enable;
  wire [15:0] divisor;
  wire [5:0]  start0, start1;
  wire        host_tx_write;
  wire [7:0]  host_tx_data;
  wire        host_rx_read;

  // ---- between the blocks ----
  wire        tick;
  wire [5:0]  pc0, pc1;
  wire [15:0] instr0, instr1;
  wire [4:0]  pins0, pins1;
  wire        sm0_push;
  wire [7:0]  sm0_push_data;
  wire        sm1_pull;
  wire [7:0]  tx_fifo_data, rx_fifo_data;
  wire        tx_fifo_empty, tx_fifo_full, rx_fifo_empty, rx_fifo_full;

  host_if u_host (
      .clk(clk), .rst_n(rst_n),
      .sclk(sclk), .mosi(mosi), .cs_n(cs_n), .miso(miso),
      .prog_we(prog_we), .prog_addr(prog_addr), .prog_data(prog_data),
      .sm_enable(sm_enable), .divisor(divisor), .start0(start0), .start1(start1),
      .tx_write(host_tx_write), .tx_data(host_tx_data), .tx_full(tx_fifo_full),
      .rx_read(host_rx_read), .rx_data(rx_fifo_data), .rx_empty(rx_fifo_empty)
  );

  prog_mem u_mem (
      .clk(clk),
      .we(prog_we), .waddr(prog_addr), .wdata(prog_data),
      .raddr_a(pc0), .rdata_a(instr0),
      .raddr_b(pc1), .rdata_b(instr1)
  );

  clk_div u_div (
      .clk(clk), .rst_n(rst_n), .divisor(divisor), .tick(tick)
  );

  // A state machine is held in reset until the host sets its enable bit,
  // so it always starts cleanly from its start line.
  state_machine u_sm0 (
      .clk(clk), .rst_n(rst_n && sm_enable[0]), .tick(tick), .start_addr(start0),
      .pc(pc0), .instr(instr0),
      .pin_in(rx), .pins(pins0),
      .pull_data(8'd0), .pull_empty(1'b1), .pull(),
      .push_data(sm0_push_data), .push_full(rx_fifo_full), .push(sm0_push)
  );

  fifo u_rx_fifo (
      .clk(clk), .rst_n(rst_n),
      .write(sm0_push), .write_data(sm0_push_data),
      .read(host_rx_read), .read_data(rx_fifo_data),
      .empty(rx_fifo_empty), .full(rx_fifo_full)
  );

  fifo u_tx_fifo (
      .clk(clk), .rst_n(rst_n),
      .write(host_tx_write), .write_data(host_tx_data),
      .read(sm1_pull), .read_data(tx_fifo_data),
      .empty(tx_fifo_empty), .full(tx_fifo_full)
  );

  state_machine u_sm1 (
      .clk(clk), .rst_n(rst_n && sm_enable[1]), .tick(tick), .start_addr(start1),
      .pc(pc1), .instr(instr1),
      .pin_in(1'b1), .pins(pins1),
      .pull_data(tx_fifo_data), .pull_empty(tx_fifo_empty), .pull(sm1_pull),
      .push_data(), .push_full(1'b1), .push()
  );

  assign tx = pins1[0];

endmodule