`default_nettype none

// CRC unit: a 16-bit checksum calculator whose formula (the "polynomial") is a setting.
// Every bit fed in updates the checksum by one step:
//   msb_first = 1 (bits arrive biggest first, e.g. SPI, SD card):   step LEFT
//       feedback = value[15] ^ bit;  value = (value << 1) ^ (feedback ? poly : 0)
//   msb_first = 0 (bits arrive smallest first, e.g. UART, Modbus):  step RIGHT ("reflected" CRC)
//       feedback = value[0]  ^ bit;  value = (value >> 1) ^ (feedback ? poly : 0)
// Smaller CRCs (CRC-5, -7, -8) fit too: shifting left, put poly and init in the TOP bits;
// shifting right, put them in the BOTTOM bits.
module crc (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [15:0] poly,       // the formula
    input  wire [15:0] init,       // the starting value
    input  wire        load,       // 1 = start again: value = init
    input  wire        msb_first,  // which way to step (see above)
    input  wire        feed,       // 1 = take in bit_in now
    input  wire        bit_in,
    output reg  [15:0] value       // the checksum so far
);

  wire        feedback = msb_first ? (value[15] ^ bit_in) : (value[0] ^ bit_in);
  wire [15:0] stepped  = msb_first ? {value[14:0], 1'b0} : {1'b0, value[15:1]};

  always @(posedge clk) begin
    if (!rst_n)
      value <= 16'd0;
    else if (load)
      value <= init;
    else if (feed)
      value <= stepped ^ (feedback ? poly : 16'd0);
  end

endmodule