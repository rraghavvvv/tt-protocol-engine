/*
 * Copyright (c) 2026 Raghav Dhariya, Nirupam Pal
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

// Top level of our Tiny Tapeout chip: connects the protocol engine core to the real pins.
//
//   ui_in[0]  = SPI sclk  (from the host)       uo_out[0] = SPI miso (to the host)
//   ui_in[1]  = SPI mosi  (from the host)
//   ui_in[2]  = SPI cs_n  (from the host)       uo_out[1] = IRQ: 1 = data waiting in the RX FIFO
//   uio[7:0]  = the 8 protocol pins: the programs choose what each one does
//               (input, output or open drain) and which state machine uses it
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

  core u_core (
      .clk (clk),
      .rst_n(rst_n),
      .sclk(ui_in[0]),
      .mosi(ui_in[1]),
      .cs_n(ui_in[2]),
      .miso(uo_out[0]),
      .irq (uo_out[1]),
      .uio_in (uio_in),
      .uio_out(uio_out),
      .uio_oe (uio_oe)
  );

  // All output pins must be assigned. If not used, assign to 0.
  assign uo_out[7:2] = 6'b0;

  // List all unused inputs to prevent warnings
  wire _unused = &{ena, ui_in[7:3], 1'b0};

endmodule