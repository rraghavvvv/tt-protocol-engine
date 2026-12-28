`default_nettype none

// Input shift register (ISR): collects bits arriving one at a time into a byte.
// The order is a setting:
//   msb_first = 0 : smallest bit first (UART). New bit enters at the top (bit 7), everyone steps right.
//   msb_first = 1 : biggest bit first (SPI, I2C). New bit enters at the bottom (bit 0), everyone steps left.
// Either way, after 8 shifts the byte is the right way round.
module input_shift (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       msb_first, // 0 = first bit is bit 0, 1 = first bit is bit 7
    input  wire       shift,     // 1 = take in one bit on this clock
    input  wire       in_bit,    // the bit to take in (from an input pin)
    output reg  [7:0] isr        // the 8 bits collected so far
);

  always @(posedge clk) begin
    if (!rst_n)
      isr <= 8'd0;
    else if (shift)
      isr <= msb_first ? {isr[6:0], in_bit}    // new bit at the bottom, everyone steps left
                       : {in_bit, isr[7:1]};   // new bit at the top, everyone steps right
  end

endmodule