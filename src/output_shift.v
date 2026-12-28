`default_nettype none

// Output shift register (OSR): holds a byte and hands it out one bit at a time.
// The order is a setting:
//   msb_first = 0 : smallest bit first (UART). Exit = bit 0, everyone steps right.
//   msb_first = 1 : biggest bit first (SPI, I2C). Exit = bit 7, everyone steps left.
module output_shift (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       msb_first,  // 0 = bit 0 goes out first, 1 = bit 7 goes out first
    input  wire       load,       // 1 = take in a new byte
    input  wire [7:0] load_data,  // the byte to take in
    input  wire       shift,      // 1 = move all bits one step toward the exit
    output wire       out_bit     // the bit at the exit
);

  reg [7:0] osr;                  // 8 flip-flops holding the byte

  assign out_bit = msb_first ? osr[7] : osr[0];

  always @(posedge clk) begin
    if (!rst_n)
      osr <= 8'd0;
    else if (load)
      osr <= load_data;                              // a new byte arrives
    else if (shift)
      osr <= msb_first ? {osr[6:0], 1'b0}            // step left; a 0 enters at the bottom
                       : {1'b0, osr[7:1]};           // step right; a 0 enters at the top
  end

endmodule