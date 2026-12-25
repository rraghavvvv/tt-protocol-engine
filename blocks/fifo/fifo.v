`default_nettype none

// FIFO ("first in, first out"): a small queue of up to 4 bytes.
// Bytes come out in the same order they went in - like a queue at a shop.
//   write = 1 : add write_data at the back   (ignored if full)
//   read  = 1 : remove the byte at the front (ignored if empty)
// read_data always shows the byte at the front, so you can look before you take it.
module fifo (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       write,        // 1 = add a byte this clock
    input  wire [7:0] write_data,   // the byte to add
    input  wire       read,         // 1 = remove the front byte this clock
    output wire [7:0] read_data,    // the byte at the front
    output wire       empty,        // 1 = nothing inside
    output wire       full          // 1 = all 4 slots used
);

  reg [7:0] slots [0:3];   // 4 slots, each 8 bits: the storage itself
  reg [1:0] wr_ptr;        // which slot the next write goes into (0..3, wraps)
  reg [1:0] rd_ptr;        // which slot holds the front byte    (0..3, wraps)
  reg [2:0] count;         // how many bytes are inside (0..4 needs 3 bits)

  assign empty     = (count == 3'd0);
  assign full      = (count == 3'd4);
  assign read_data = slots[rd_ptr];

  wire do_write = write && !full;     // never write into a full FIFO
  wire do_read  = read  && !empty;   // never read from an empty FIFO

  always @(posedge clk) begin
    if (!rst_n) begin
      wr_ptr <= 2'd0;
      rd_ptr <= 2'd0;
      count  <= 3'd0;
    end else begin
      if (do_write) begin
        slots[wr_ptr] <= write_data;   // put the byte in the next free slot
        wr_ptr <= wr_ptr + 2'd1;       // 3 + 1 wraps to 0: a circle of slots
      end
      if (do_read)
        rd_ptr <= rd_ptr + 2'd1;       // the next slot is now the front

      if (do_write && !do_read)
        count <= count + 3'd1;         // one in, none out
      else if (do_read && !do_write)
        count <= count - 3'd1;         // one out, none in
      // both or neither: count stays the same
    end
  end

endmodule