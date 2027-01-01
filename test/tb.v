`default_nettype none
`timescale 1ns / 1ps

/* Testbench: the chip plus a model of the board around its 8 protocol pins.
   Each protocol pin is a wire with a pull-up resistor (like an I2C bus):
     - if the chip drives the pin (uio_oe = 1), the wire carries uio_out
     - if nobody drives it, the pull-up makes it 1
     - the test can also pull any pin low from outside (extN = 0), like another device would
   So pN is what you would see with an oscilloscope on protocol pin N.
*/
module tb ();

  initial begin
    $dumpfile("tb.fst");
    $dumpvars(0, tb);
    #1;
  end

  reg clk;
  reg rst_n;
  reg ena;

  // host SPI
  reg  sclk, mosi, cs_n;
  wire miso;

  // outside devices on the protocol pins: 1 = let go, 0 = pull low
  reg ext0, ext1, ext2, ext3, ext4, ext5, ext6, ext7;

  wire [7:0] ui_in = {5'b0, cs_n, mosi, sclk};
  wire [7:0] uo_out;
  wire [7:0] uio_out;
  wire [7:0] uio_oe;

  // the wires on the board: chip drives, or pull-up gives 1; anyone pulling low wins
  wire [7:0] ext  = {ext7, ext6, ext5, ext4, ext3, ext2, ext1, ext0};
  wire [7:0] line = ((uio_oe & uio_out) | ~uio_oe) & ext;
  wire [7:0] uio_in = line;

  wire p0 = line[0], p1 = line[1], p2 = line[2], p3 = line[3];
  wire p4 = line[4], p5 = line[5], p6 = line[6], p7 = line[7];

  assign miso = uo_out[0];
  wire irq = uo_out[1];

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