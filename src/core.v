`default_nettype none

// The core: a reprogrammable protocol engine.
//
//   host --SPI--> [host interface] --writes--> program memory, config registers, TX FIFO
//                                  <--reads--- RX FIFO, status
//   state machines 0 and 1 (run from start0 / start1), each wired to the pins,
//   and to the TX FIFO (PULL) and RX FIFO (PUSH) as the host chooses (register 8)
//   pin unit: connects both machines to the 8 real pins (uio), with pin base + owner
//   CRC unit: a checksum of the bits one machine sends or reads, formula set by the host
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
    output wire irq,              // 1 = the RX FIFO has data for the host (so it needn't keep asking)
    // the 8 protocol pins
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe
);

  // ---- from the host interface ----
  wire        prog_we;
  wire [5:0]  prog_addr;
  wire [15:0] prog_data;
  wire [1:0]  sm_enable;
  wire [15:0] divisor;
  wire [5:0]  start0, start1;
  wire [2:0]  base0, base1;
  wire [7:0]  owner;
  wire [5:0]  smcfg;
  wire [15:0] crc_poly, crc_init;
  wire        host_crc_load;
  wire [5:0]  jmp_pins;
  wire        host_tx_write;
  wire [7:0]  host_tx_data;
  wire        host_rx_read;

  // ---- between the blocks ----
  wire        tick;
  wire [5:0]  pc0, pc1;
  wire [15:0] instr0, instr1;
  wire [7:0]  sm0_in, sm0_out, sm0_oe;
  wire [7:0]  sm1_in, sm1_out, sm1_oe;
  wire        sm0_pull, sm1_pull;
  wire        sm0_push, sm1_push;
  wire [7:0]  sm0_push_data, sm1_push_data;
  wire [7:0]  tx_fifo_data, rx_fifo_data;
  wire        tx_fifo_empty, tx_fifo_full, rx_fifo_empty, rx_fifo_full;
  wire [15:0] crc_value;
  wire        sm0_crc_feed, sm0_crc_bit, sm0_crc_restart;
  wire        sm1_crc_feed, sm1_crc_bit, sm1_crc_restart;

  host_if u_host (
      .clk(clk), .rst_n(rst_n),
      .sclk(sclk), .mosi(mosi), .cs_n(cs_n), .miso(miso),
      .prog_we(prog_we), .prog_addr(prog_addr), .prog_data(prog_data),
      .sm_enable(sm_enable), .divisor(divisor), .start0(start0), .start1(start1),
      .base0(base0), .base1(base1), .owner(owner), .smcfg(smcfg),
      .crc_poly(crc_poly), .crc_init(crc_init), .crc_load(host_crc_load), .jmp_pins(jmp_pins),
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

  // ---- FIFO routing: the host chooses which machine uses each FIFO (register 8) ----
  //   smcfg[0] = 1: machine 1 PULLs from the TX FIFO (else machine 0)
  //   smcfg[1] = 1: machine 1 PUSHes into the RX FIFO (else machine 0)
  // A machine that is not connected sees "empty" / "full", so a stray PULL or PUSH just waits.
  wire tx_to_sm1   = smcfg[0];
  wire rx_from_sm1 = smcfg[1];

  // A state machine is held in reset until the host sets its enable bit,
  // so it always starts cleanly from its start line.
  state_machine u_sm0 (
      .clk(clk), .rst_n(rst_n && sm_enable[0]), .tick(tick), .start_addr(start0),
      .msb_first(smcfg[2]), .jmp_pin(jmp_pins[2:0]),
      .pc(pc0), .instr(instr0),
      .pins_in(sm0_in), .pins_out(sm0_out), .pins_oe(sm0_oe),
      .pull_data(tx_fifo_data), .pull_empty(tx_to_sm1 ? 1'b1 : tx_fifo_empty), .pull(sm0_pull),
      .push_data(sm0_push_data), .push_full(rx_from_sm1 ? 1'b1 : rx_fifo_full), .push(sm0_push),
      .crc_value(crc_value), .crc_from_in(smcfg[5]),
      .crc_feed(sm0_crc_feed), .crc_bit(sm0_crc_bit), .crc_restart(sm0_crc_restart)
  );

  fifo u_rx_fifo (
      .clk(clk), .rst_n(rst_n),
      .write(rx_from_sm1 ? sm1_push : sm0_push),
      .write_data(rx_from_sm1 ? sm1_push_data : sm0_push_data),
      .read(host_rx_read), .read_data(rx_fifo_data),
      .empty(rx_fifo_empty), .full(rx_fifo_full)
  );

  fifo u_tx_fifo (
      .clk(clk), .rst_n(rst_n),
      .write(host_tx_write), .write_data(host_tx_data),
      .read(tx_to_sm1 ? sm1_pull : sm0_pull), .read_data(tx_fifo_data),
      .empty(tx_fifo_empty), .full(tx_fifo_full)
  );

  state_machine u_sm1 (
      .clk(clk), .rst_n(rst_n && sm_enable[1]), .tick(tick), .start_addr(start1),
      .msb_first(smcfg[3]), .jmp_pin(jmp_pins[5:3]),
      .pc(pc1), .instr(instr1),
      .pins_in(sm1_in), .pins_out(sm1_out), .pins_oe(sm1_oe),
      .pull_data(tx_fifo_data), .pull_empty(tx_to_sm1 ? tx_fifo_empty : 1'b1), .pull(sm1_pull),
      .push_data(sm1_push_data), .push_full(rx_from_sm1 ? rx_fifo_full : 1'b1), .push(sm1_push),
      .crc_value(crc_value), .crc_from_in(smcfg[5]),
      .crc_feed(sm1_crc_feed), .crc_bit(sm1_crc_bit), .crc_restart(sm1_crc_restart)
  );

  // ---- CRC unit: fed by one machine (register 8, bit 4), stepping the same way that machine shifts ----
  wire crc_from_sm1 = smcfg[4];
  crc u_crc (
      .clk(clk), .rst_n(rst_n),
      .poly(crc_poly), .init(crc_init),
      .load(host_crc_load || (crc_from_sm1 ? sm1_crc_restart : sm0_crc_restart)),
      .msb_first(crc_from_sm1 ? smcfg[3] : smcfg[2]),
      .feed(crc_from_sm1 ? sm1_crc_feed : sm0_crc_feed),
      .bit_in(crc_from_sm1 ? sm1_crc_bit : sm0_crc_bit),
      .value(crc_value)
  );

  assign irq = !rx_fifo_empty;

  pin_unit u_pins (
      .clk(clk), .rst_n(rst_n),
      .uio_in(uio_in), .base0(base0), .base1(base1), .owner(owner),
      .sm0_in(sm0_in), .sm0_out(sm0_out), .sm0_oe(sm0_oe),
      .sm1_in(sm1_in), .sm1_out(sm1_out), .sm1_oe(sm1_oe),
      .uio_out(uio_out), .uio_oe(uio_oe)
  );

endmodule