`default_nettype none

// Program memory: 64 lines of 16 bits that the HOST can write while the chip is running.
// This is what makes the chip reprogrammable: no program is baked in.
// One write port (for the host) and two read ports (one per state machine), so both
// machines can fetch an instruction on the same clock.
module prog_mem (
    input  wire        clk,
    // write port: the host loads instructions
    input  wire        we,          // 1 = write wdata into line waddr on this clock
    input  wire [5:0]  waddr,
    input  wire [15:0] wdata,
    // read port A (state machine 0)
    input  wire [5:0]  raddr_a,
    output wire [15:0] rdata_a,
    // read port B (state machine 1)
    input  wire [5:0]  raddr_b,
    output wire [15:0] rdata_b
);

  reg [15:0] lines [0:63];          // 64 lines x 16 bits = 1024 flip-flops

  always @(posedge clk) begin
    if (we)
      lines[waddr] <= wdata;
  end

  assign rdata_a = lines[raddr_a];  // reading is instant: just a big multiplexer
  assign rdata_b = lines[raddr_b];

endmodule