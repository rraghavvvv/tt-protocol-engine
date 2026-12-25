`default_nettype none

// Program counter (PC): remembers which instruction the chip is on.
// Each clock it does one of three things:
//   hold  (step = 0)            -> stay on the same line
//   next  (step = 1, jump = 0)  -> go to the next line
//   jump  (step = 1, jump = 1)  -> go to line jump_addr
// On reset it goes to start_addr, so two machines can run two programs from one memory.
module program_counter (
    input  wire       clk,        // the chip's clock
    input  wire       rst_n,      // reset, active low: go back to start_addr
    input  wire [5:0] start_addr, // the line this program starts on
    input  wire       step,       // 1 = move on this clock (else hold)
    input  wire       jump,       // 1 = move to jump_addr instead of the next line
    input  wire [5:0] jump_addr,  // where to jump (0..63)
    output reg  [5:0] pc          // the current line (0..63)
);

  always @(posedge clk) begin
    if (!rst_n)
      pc <= start_addr;           // reset: start at the program's first line
    else if (step) begin
      if (jump)
        pc <= jump_addr;          // jump: go wherever we're told
      else
        pc <= pc + 6'd1;          // next: add 1 (63 + 1 wraps to 0 in 6 bits)
    end
    // step = 0: no assignment, so the flip-flops keep their value (hold)
  end

endmodule