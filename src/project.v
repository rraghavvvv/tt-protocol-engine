/*
 * Copyright (c) 2026 Raghav Dhariya, Nirupam Pal
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

// Top level of our Tiny Tapeout chip: connects the protocol engine core to the real pins.
//
//   ui_in[0]  = SPI sclk  (from the host)       uo_out[0] = SPI miso (to the host)
//   ui_in[1]  = SPI mosi  (from the host)
//   ui_in[2]  = SPI cs_n  (from the host)
//   uio[0]    = protocol pin 0: input  (UART rx for now)
//   uio[1]    = protocol pin 1: output (UART tx for now)
module tt_um_rraghavvvv_protoeng (
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    input  wire       ena,      // always 1 when the design is powered, so you can ignore it
    input  wire       clk,      // clock
    input  wire       rst_n     // reset_n - low to reset
);

  wire tx;

  core u_core (
      .clk (clk),
      .rst_n(rst_n),
      .sclk(ui_in[0]),
      .mosi(ui_in[1]),
      .cs_n(ui_in[2]),
      .miso(uo_out[0]),
      .rx  (uio_in[0]),
      .tx  (tx)
  );

  // All output pins must be assigned. If not used, assign to 0.
  assign uo_out[7:1] = 7'b0;
  assign uio_out     = {6'b0, tx, 1'b0};   // uio[1] drives tx
  assign uio_oe      = 8'b0000_0010;       // only uio[1] is an output (for now)

  // List all unused inputs to prevent warnings
  wire _unused = &{ena, ui_in[7:3], uio_in[7:1], 1'b0};

endmodule