`default_nettype none

// Pin unit: connects the two state machines to the 8 real protocol pins (uio[7:0]).
//
//  * Synchronizes the 8 input pins (they come from outside the chip).
//  * Pin base: each machine's pin 0 can be ANY real pin. Machine pin k = real pin (base + k) mod 8.
//    So the same program can run on any pins, just by changing the base.
//  * Owner: for each real pin, one bit says which machine drives it (0 = machine 0, 1 = machine 1).
//    Every machine can READ every pin.
module pin_unit (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [7:0] uio_in,       // the real pins, raw from outside
    input  wire [2:0] base0,        // machine 0's pin 0 = real pin base0
    input  wire [2:0] base1,        // machine 1's pin 0 = real pin base1
    input  wire [7:0] owner,        // bit i: which machine drives real pin i
    // machine 0 (its own numbering)
    output wire [7:0] sm0_in,
    input  wire [7:0] sm0_out,
    input  wire [7:0] sm0_oe,
    // machine 1 (its own numbering)
    output wire [7:0] sm1_in,
    input  wire [7:0] sm1_out,
    input  wire [7:0] sm1_oe,
    // the real pins
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe
);

  wire [7:0] pins;                                    // the real pins, synchronized
  sync2 #(.WIDTH(8)) u_sync (.clk(clk), .rst_n(rst_n), .d(uio_in), .q(pins));

  // Rotating by "base": write the 8 bits twice in a row, then cut a window out of the 16.
  //   real -> machine:  machine pin k = real pin (k + base) mod 8
  //   machine -> real:  real pin i    = machine pin (i - base) mod 8
  wire [15:0] in0  = {pins, pins} >> base0;
  wire [15:0] in1  = {pins, pins} >> base1;
  wire [15:0] out0 = {sm0_out, sm0_out} << base0;
  wire [15:0] oe0  = {sm0_oe,  sm0_oe}  << base0;
  wire [15:0] out1 = {sm1_out, sm1_out} << base1;
  wire [15:0] oe1  = {sm1_oe,  sm1_oe}  << base1;

  assign sm0_in = in0[7:0];
  assign sm1_in = in1[7:0];

  // each real pin listens to its owner only
  assign uio_out = (owner & out1[15:8]) | (~owner & out0[15:8]);
  assign uio_oe  = (owner & oe1[15:8])  | (~owner & oe0[15:8]);

  wire _unused = &{in0[15:8], in1[15:8], out0[7:0], oe0[7:0], out1[7:0], oe1[7:0], 1'b0};

endmodule