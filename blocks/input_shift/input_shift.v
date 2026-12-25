`default_nettype none

// Input shift register (ISR): collects bits arriving one at a time into a byte.
// Each "shift", every bit steps one place right and the new bit enters at the top (bit 7).
// UART sends the smallest bit first, so after 8 shifts the first bit has
// travelled all the way down to bit 0 - the byte comes out the right way round.
module input_shift (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       shift,     // 1 = take in one bit on this clock
    input  wire       in_bit,    // the bit to take in (from an input pin)
    output reg  [7:0] isr        // the 8 bits collected so far
);

  always @(posedge clk) begin
    if (!rst_n)
      isr <= 8'd0;
    else if (shift)
      isr <= {in_bit, isr[7:1]};   // new bit in at the top, everyone else steps right
  end

endmodule