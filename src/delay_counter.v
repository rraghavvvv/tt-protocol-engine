`default_nettype none

// Delay counter: makes each instruction last (1 + delay) ticks.
// The delay comes from bits [12:10] of the instruction (0..7).
//
//   execute = 1 on the instruction's FIRST tick  -> do its action (once)
//   advance = 1 on the instruction's LAST tick   -> move the program counter
//
// Example, delay = 2:   tick 1: execute    tick 2: wait    tick 3: advance
// Example, delay = 0:   tick 1: execute AND advance (same tick)
module delay_counter (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       tick,      // from the clock divider: a step happens now
    input  wire [2:0] delay,     // the current instruction's delay field
    output wire       execute,   // first tick of this instruction
    output wire       advance    // last tick of this instruction
);

  reg [2:0] left;                // extra ticks still to wait (0 = none)

  wire first = (left == 3'd0);   // not waiting, so this is a fresh instruction

  assign execute = tick && first;
  assign advance = tick && (first ? (delay == 3'd0) : (left == 3'd1));

  always @(posedge clk) begin
    if (!rst_n)
      left <= 3'd0;
    else if (tick) begin
      if (first)
                        left <= delay;           // start waiting (stays 0 if there is no delay)
      else
        left <= left - 3'd1;     // one wait tick done
    end
  end

endmodule