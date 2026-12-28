`default_nettype none

// Output shift register (OSR): holds a byte and hands it out one bit at a time.
//
//   load  = 1 : copy a whole new byte in (from load_data)
//   shift = 1 : move every bit one place to the right; a 0 comes in at the top
//   out_bit   : the bit currently at the "exit" (bit 0) - the next one to send
//
// Bits leave smallest-first (bit 0 first), which is exactly what UART needs.
module output_shift (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       load,       // 1 = take in a new byte
    input  wire [7:0] load_data,  // the byte to take in
    input  wire       shift,      // 1 = move all bits one step right
    output wire       out_bit     // the bit at the exit (bit 0)
);

  reg [7:0] osr;                  // 8 flip-flops holding the byte

  assign out_bit = osr[0];        // the exit is always bit 0

  always @(posedge clk) begin
    if (!rst_n)
      osr <= 8'd0;
    else if (load)
      osr <= load_data;           // a new byte arrives
    else if (shift)
          osr <= {1'b0, osr[7:1]};       // everyone steps right; a 0 enters at the top
  end

endmodule