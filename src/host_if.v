`default_nettype none

// Host interface: turns SPI bytes from the host into actions inside the chip.
// Every SPI frame (cs_n low ... cs_n high) is one command. The first byte says which:
//
//   0x01 WRITE_PROG  addr, hi, lo, hi, lo, ...  write instructions starting at line addr
//   0x02 WRITE_REG   reg, value, reg, value ... set configuration registers
//   0x03 WRITE_TX    byte, byte, ...            put bytes into the TX FIFO
//   0x04 READ_RX     (dummy bytes)              read bytes out of the RX FIFO (reply = byte, or 0 if empty)
//   0x05 STATUS      (one dummy byte)           reply = {4'b0, sm_enable, tx_full, rx_empty}
//
// Registers: 0 = CTRL (bit 0 runs state machine 0, bit 1 runs state machine 1)
//            1 = divisor low byte, 2 = divisor high byte
//            3 = state machine 0 start line, 4 = state machine 1 start line
//            5 = state machine 0 pin base, 6 = state machine 1 pin base (which real pin is its pin 0)
//            7 = pin owner (bit i = 1: real pin i is driven by state machine 1, else by 0)
//            8 = machine setup: bit 0 = which machine PULLs from the TX FIFO (0 or 1)
//                               bit 1 = which machine PUSHes into the RX FIFO (0 or 1)
//                               bit 2 = machine 0 shifts biggest bit first, bit 3 = machine 1 does
//                               bit 4 = which machine feeds the CRC unit (0 or 1)
//                               bit 5 = the CRC takes the bits that machine reads with IN (1)
//                                       or the bits it sends with OUT (0)
//            9 = CRC polynomial low byte, 10 = CRC polynomial high byte
//           11 = CRC start value low byte, 12 = CRC start value high byte
//                (writing 11 or 12 also restarts the CRC from the start value)
//           13 = JMP pins: bits 2-0 = machine 0's JMP pin, bits 5-3 = machine 1's (for JMP PIN / JMP !PIN)
module host_if (
    input  wire        clk,
    input  wire        rst_n,
    // SPI pins
    input  wire        sclk,
    input  wire        mosi,
    input  wire        cs_n,
    output wire        miso,
    // program memory write port
    output reg         prog_we,
    output reg  [5:0]  prog_addr,
    output reg  [15:0] prog_data,
    // configuration registers
    output reg  [1:0]  sm_enable,
    output reg  [15:0] divisor,
    output reg  [5:0]  start0,
    output reg  [5:0]  start1,
    output reg  [2:0]  base0,
    output reg  [2:0]  base1,
    output reg  [7:0]  owner,
    output reg  [5:0]  smcfg,
    // CRC unit settings
    output reg  [15:0] crc_poly,
    output reg  [15:0] crc_init,
    output reg         crc_load,      // 1 for one clock: restart the CRC from crc_init
    output reg  [5:0]  jmp_pins,      // each machine's JMP pin
    // TX FIFO write side
    output reg         tx_write,
    output reg  [7:0]  tx_data,
    input  wire        tx_full,
    // RX FIFO read side
    output wire        rx_read,
    input  wire [7:0]  rx_data,
    input  wire        rx_empty
);

  // ---- the commands ----
  localparam CMD_PROG   = 8'h01;
  localparam CMD_REG    = 8'h02;
  localparam CMD_TX     = 8'h03;
  localparam CMD_RX     = 8'h04;
  localparam CMD_STATUS = 8'h05;

  // ---- the states of the command machine ----
  localparam S_IDLE   = 3'd0;   // waiting for a command byte
  localparam S_PROG   = 3'd1;
  localparam S_REG    = 3'd2;
  localparam S_TX     = 3'd3;
  localparam S_RX     = 3'd4;
  localparam S_STATUS = 3'd5;
  localparam S_SKIP   = 3'd6;   // unknown command: ignore the rest of the frame

  reg [2:0] state;
  reg [1:0] phase;              // which byte of a group we're on (e.g. addr / hi / lo)
  reg [7:0] hold;               // remembers a byte until its partner arrives

  // READ_RX: a snapshot of the RX FIFO's front byte, taken right after each byte finishes.
  // It is what we send during the NEXT byte, and we only remove it from the FIFO once
  // that byte has really gone out (see rx_read). Without the snapshot, a byte that arrives
  // in the middle of a transfer gets removed without ever being sent: a lost byte.
  reg       take_snapshot;
  reg [7:0] rx_reply;
  reg       rx_reply_valid;     // 1 = rx_reply is a real byte (the FIFO wasn't empty)

  wire [7:0] byte_in;
  wire       byte_valid;
  wire       selected;
  reg  [7:0] reply;

  spi_target u_spi (
      .clk(clk), .rst_n(rst_n),
      .sclk(sclk), .mosi(mosi), .cs_n(cs_n), .miso(miso),
      .rx_byte(byte_in), .rx_valid(byte_valid),
      .tx_byte(reply), .selected(selected)
  );

  // ---- what we send back depends on the command ----
  always @(*) begin
    case (state)
      S_RX:     reply = rx_reply;
      S_STATUS: reply = {4'b0000, sm_enable, tx_full, rx_empty};
      default:  reply = 8'h00;
    endcase
  end

  // READ_RX: a byte just finished, so the snapshot we sent during it has reached the host.
  // Remove it from the FIFO, but only if it was a real byte.
  assign rx_read = (state == S_RX) && byte_valid && rx_reply_valid;

  // ---- the command machine ----
  always @(posedge clk) begin
    if (!rst_n) begin
      state     <= S_IDLE;
      phase     <= 2'd0;
      hold      <= 8'd0;
      prog_we   <= 1'b0;
      prog_addr <= 6'd0;
      prog_data <= 16'd0;
      tx_write  <= 1'b0;
      tx_data   <= 8'd0;
      sm_enable <= 2'b00;
      divisor   <= 16'd1;
      start0    <= 6'd0;
      start1    <= 6'd16;
      base0     <= 3'd0;
      base1     <= 3'd0;
      owner     <= 8'd0;
      smcfg     <= 6'b000001;             // UART default: machine 1 sends, machine 0 receives
      crc_poly  <= 16'd0;
      crc_init  <= 16'd0;
      crc_load  <= 1'b0;
      jmp_pins  <= 6'd0;
      take_snapshot  <= 1'b0;
      rx_reply       <= 8'd0;
      rx_reply_valid <= 1'b0;
    end else begin
      prog_we  <= 1'b0;                          // one-clock pulses, unless set below
      tx_write <= 1'b0;
      crc_load <= 1'b0;

      // one clock after a byte finishes in (or into) READ_RX, the FIFO has settled: snapshot it
      take_snapshot <= byte_valid && ((state == S_IDLE && byte_in == CMD_RX) || state == S_RX);
      if (take_snapshot) begin
        rx_reply       <= rx_empty ? 8'h00 : rx_data;
        rx_reply_valid <= !rx_empty;
      end
      if (prog_we)
        prog_addr <= prog_addr + 6'd1;           // after each write, move to the next line

      if (!selected) begin                       // frame over: wait for the next command
        state <= S_IDLE;
        phase <= 2'd0;
        rx_reply_valid <= 1'b0;
      end else if (byte_valid) begin
        case (state)
          S_IDLE: begin                          // first byte of the frame = the command
            phase <= 2'd0;
            case (byte_in)
              CMD_PROG:   state <= S_PROG;
              CMD_REG:    state <= S_REG;
              CMD_TX:     state <= S_TX;
              CMD_RX:     state <= S_RX;
              CMD_STATUS: state <= S_STATUS;
              default:    state <= S_SKIP;
            endcase
          end

          S_PROG: begin                          // addr, then (hi, lo) pairs
            case (phase)
              2'd0: begin prog_addr <= byte_in[5:0]; phase <= 2'd1; end
              2'd1: begin hold <= byte_in;           phase <= 2'd2; end
              default: begin
                prog_data <= {hold, byte_in};
                prog_we   <= 1'b1;
                phase     <= 2'd1;                // next pair goes to the next line
              end
            endcase
          end

          S_REG: begin                           // (reg, value) pairs
            if (phase == 2'd0) begin
              hold  <= byte_in;
              phase <= 2'd1;
            end else begin
              case (hold)
                8'd0: sm_enable      <= byte_in[1:0];
                8'd1: divisor[7:0]   <= byte_in;
                8'd2: divisor[15:8]  <= byte_in;
                8'd3: start0         <= byte_in[5:0];
                8'd4: start1         <= byte_in[5:0];
                8'd5: base0          <= byte_in[2:0];
                8'd6: base1          <= byte_in[2:0];
                8'd7: owner          <= byte_in;
                8'd8: smcfg          <= byte_in[5:0];
                8'd9:  crc_poly[7:0]  <= byte_in;
                8'd10: crc_poly[15:8] <= byte_in;
                8'd11: begin crc_init[7:0]  <= byte_in; crc_load <= 1'b1; end
                8'd12: begin crc_init[15:8] <= byte_in; crc_load <= 1'b1; end
                8'd13: jmp_pins       <= byte_in[5:0];
                default: ;                         // unknown register: ignore
              endcase
              phase <= 2'd0;
            end
          end

          S_TX: begin                            // every byte goes into the TX FIFO
            tx_data  <= byte_in;
            tx_write <= 1'b1;
          end

          default: ;                             // S_RX, S_STATUS, S_SKIP: nothing to store
        endcase
      end
    end
  end

endmodule