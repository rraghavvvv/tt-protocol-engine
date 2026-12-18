`default_nettype none

// Clock divider: makes a 1-clock-long "tick" pulse every N clocks.
// Our chip's brain (the sequencer) will only take a step on a tick,
// so N sets how fast the brain runs.
module clk_div (
    input  wire        clk,      // the chip's clock
    input  wire        rst_n,    // reset, active low (0 = reset)
    input  wire [15:0] divisor,  // N: clocks per tick (use 1 or more)
    output reg         tick      // 1 for one clock, every N clocks
);

  reg [15:0] count;              // counts 0, 1, 2 ... N-1, then repeats

  always @(posedge clk) begin
    if (!rst_n) begin
      count <= 16'd0;
      tick  <= 1'b0;
            end else if (count >= divisor - 16'd1) begin
      count <= 16'd0;            // reached N-1: start again
      tick  <= 1'b1;             // and fire a tick
    end else begin
      count <= count + 16'd1;    // otherwise keep counting
      tick  <= 1'b0;
    end
  end

endmodule