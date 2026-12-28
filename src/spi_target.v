`default_nettype none

// SPI target (also called "SPI slave"): how the host talks to our chip.
// SPI mode 0, most significant bit first. The host drives sclk, mosi and cs_n.
//   cs_n low  = "I'm talking to you"
//   sclk rise = we read one bit from mosi
//   sclk fall = we put our next bit on miso
// sclk comes from OUTSIDE (a different clock), so all three inputs go through a synchronizer
// and we watch for sclk edges using our own clock. Rule of thumb: sclk at most clk / 8.
module spi_target (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       sclk,        // host's SPI clock (raw pin)
    input  wire       mosi,        // host -> chip data (raw pin)
    input  wire       cs_n,        // chip select, active low (raw pin)
    output wire       miso,        // chip -> host data
    output reg  [7:0] rx_byte,     // the last byte the host sent
    output reg        rx_valid,    // 1 for one clock when a new rx_byte has arrived
    input  wire [7:0] tx_byte,     // the byte we send next (taken at the start of each byte)
    output wire       selected     // 1 while cs_n is low (synchronized): "a frame is going on"
);

  // ---- make the outside signals safe ----
  wire sclk_s, mosi_s, cs_n_s;
  sync2 #(.WIDTH(3)) u_sync (
      .clk(clk), .rst_n(rst_n),
      .d({sclk, mosi, cs_n}),
      .q({sclk_s, mosi_s, cs_n_s})
  );

  // ---- edge detector: compare sclk now with sclk one clock ago ----
  reg  sclk_prev;
  wire sclk_rise = sclk_s && !sclk_prev;   // was 0, now 1
  wire sclk_fall = !sclk_s && sclk_prev;   // was 1, now 0

  reg [2:0] bit_count;    // which bit of the byte we're on (0..7)
  reg [7:0] shift_in;     // bits arriving from mosi
  reg [7:0] shift_out;    // bits leaving on miso

  assign miso = shift_out[7];              // SPI sends the biggest bit first
  assign selected = !cs_n_s;

  always @(posedge clk) begin
    if (!rst_n) begin
      sclk_prev <= 1'b0;
      bit_count <= 3'd0;
      shift_in  <= 8'd0;
      shift_out <= 8'd0;
      rx_byte   <= 8'd0;
      rx_valid  <= 1'b0;
    end else begin
      sclk_prev <= sclk_s;
      rx_valid  <= 1'b0;                   // a one-clock pulse, unless set below

      if (cs_n_s) begin                    // not selected: get ready for a new byte
        bit_count <= 3'd0;
        shift_out <= tx_byte;              // first bit must be on miso before the first sclk rise
      end else begin
        if (sclk_rise) begin               // read one bit
          shift_in  <= {shift_in[6:0], mosi_s};
          bit_count <= bit_count + 3'd1;   // 7 + 1 wraps to 0: next byte
          if (bit_count == 3'd7) begin
            rx_byte  <= {shift_in[6:0], mosi_s};
            rx_valid <= 1'b1;
          end
        end
        if (sclk_fall) begin               // put out the next bit
          if (bit_count == 3'd0)
            shift_out <= tx_byte;          // a byte just finished: start sending the next one
          else
            shift_out <= {shift_out[6:0], 1'b0};
        end
      end
    end
  end

endmodule