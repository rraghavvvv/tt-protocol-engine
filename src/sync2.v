`default_nettype none

// 2-flip-flop synchronizer: makes signals from outside the chip safe to use inside it.
// An outside pin can change at ANY moment, even right at a clock edge. The first flip-flop
// may then go "metastable" (stuck between 0 and 1 for a moment). The second flip-flop gives
// it a whole clock to settle, so the rest of the chip only ever sees a clean 0 or 1.
// Cost: the signal arrives 2 clocks late.
module sync2 #(
    parameter WIDTH = 1                  // how many pins to synchronize
) (
    input  wire             clk,
    input  wire             rst_n,
    input  wire [WIDTH-1:0] d,           // raw pins from outside (unsafe)
    output reg  [WIDTH-1:0] q            // the same pins, 2 clocks later (safe)
);

  reg [WIDTH-1:0] stage1;                // the flip-flop that may go metastable

  always @(posedge clk) begin
    if (!rst_n) begin
      stage1 <= {WIDTH{1'b1}};           // reset to 1s: most buses idle high (UART, I2C, 1-Wire)
      q      <= {WIDTH{1'b1}};
    end else begin
      stage1 <= d;                       // catch the pin (may wobble for a moment)
      q      <= stage1;                  // one clock later: settled, safe to use
    end
  end

endmodule