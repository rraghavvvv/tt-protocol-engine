`default_nettype none
`timescale 1ns / 1ps

/* This testbench just instantiates the chip and gives its pins friendly names
   that the cocotb test (test.py) can drive and watch.
*/
module tb ();

  // Dump the signals to a FST file. You can view it with gtkwave or surfer.
  initial begin
    $dumpfile("tb.fst");
    $dumpvars(0, tb);
    #1;
  end

  reg clk;
  reg rst_n;
  reg ena;

  // friendly names for the pins we use
  reg  sclk, mosi, cs_n;     // host SPI, driven by the test
  reg  rx;                   // UART into the chip, driven by the test
  wire miso;                 // host SPI, from the chip
  wire tx;                   // UART out of the chip

  wire [7:0] ui_in  = {5'b0, cs_n, mosi, sclk};
  wire [7:0] uio_in = {7'b0, rx};
  wire [7:0] uo_out;
  wire [7:0] uio_out;
  wire [7:0] uio_oe;

  assign miso = uo_out[0];
  assign tx   = uio_out[1];

  tt_um_rraghavvvv_protoeng user_project (
      .ui_in  (ui_in),    // Dedicated inputs
      .uo_out (uo_out),   // Dedicated outputs
      .uio_in (uio_in),   // IOs: Input path
      .uio_out(uio_out),  // IOs: Output path
      .uio_oe (uio_oe),   // IOs: Enable path (active high: 0=input, 1=output)
      .ena    (ena),      // enable - goes high when design is selected
      .clk    (clk),      // clock
      .rst_n  (rst_n)     // not reset
  );

endmodule