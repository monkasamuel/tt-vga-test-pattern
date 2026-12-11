/*
 * OLED Video + Mini Probe MAX for Tiny Tapeout (1x1 tile)
 *
 * Main feature: streams video from a PC over UART to an SSD1306 128x64 SPI OLED.
 * Lab tools on the VGA screen: 2-channel logic probe and frequency meter,
 * plus a square-wave signal generator and a VGA test pattern.
 *
 * Inputs
 *   ui[1:0]  VGA mode: 00 test pattern, 01 logic probe, 10 frequency meter, 11 colour bars
 *   ui[2]    UART speed: 0 = 1000000 baud, 1 = 115200 baud (needs a 25.175 MHz clock)
 *   ui[3]    UART RX (8N1)
 *   ui[5:4]  signal generator: 00 ~24.6 kHz, 01 ~6.1 kHz, 10 ~1.5 kHz, 11 ~384 Hz
 *   ui[6]    probe CH0 and frequency meter input
 *   ui[7]    probe CH1
 *
 * Outputs
 *   uo[7:0]  Tiny VGA PMOD
 *   uio[0]   OLED CS (active low)   uio[1] OLED MOSI   uio[3] OLED SCK (~6.3 MHz)
 *   uio[4]   OLED D/C               uio[5] OLED RES    uio[6] signal generator out
 *   uio[2]   UART TX: every second sends the frequency reading as "F1234\r\n" (hex),
 *            or "O" instead of "F" on overflow. Same baud rate as RX.
 *   uio[7]   audio probe (buzzer/piezo): high tone while CH0 is high,
 *            low tone if CH0 toggled during the last frame
 *
 * UART byte protocol
 *   0x7E  following bytes are OLED commands (D/C = 0)
 *   0x7F  following bytes are pixel data    (D/C = 1)
 *   0x7D  escape: the next byte is sent as-is
 *   any other byte is sent straight to the OLED
 *
 * Self-test: wire uio[6] to ui[6] and pick mode 10; the meter reads the generator.
 */

`default_nettype none

module tt_um_monkasamuel_video_probe_max (
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);

  // =========================================================
  // VGA timing (640x480 @ 60 Hz)
  // =========================================================
  localparam H_DISPLAY = 640, H_FRONT = 16, H_SYNC = 96, H_BACK = 48;
  localparam V_DISPLAY = 480, V_FRONT = 10, V_SYNC = 2,  V_BACK = 33;
  localparam H_TOTAL = H_DISPLAY + H_FRONT + H_SYNC + H_BACK;  // 800
  localparam V_TOTAL = V_DISPLAY + V_FRONT + V_SYNC + V_BACK;  // 525

  reg [9:0] hpos;
  reg [9:0] vpos;
  reg [7:0] frame;

  wire h_end     = (hpos == H_TOTAL - 1);
  wire v_end     = (vpos == V_TOTAL - 1);
  wire frame_end = h_end & v_end;

  always @(posedge clk) begin
    if (!rst_n) begin
      hpos  <= 10'd0;
      vpos  <= 10'd0;
      frame <= 8'd0;
    end else if (h_end) begin
      hpos <= 10'd0;
      if (v_end) begin
        vpos  <= 10'd0;
        frame <= frame + 8'd1;
      end else begin
        vpos <= vpos + 10'd1;
      end
    end else begin
      hpos <= hpos + 10'd1;
    end
  end

  wire hsync = ~((hpos >= H_DISPLAY + H_FRONT) && (hpos < H_DISPLAY + H_FRONT + H_SYNC));
  wire vsync = ~((vpos >= V_DISPLAY + V_FRONT) && (vpos < V_DISPLAY + V_FRONT + V_SYNC));
  wire video_on = (hpos < H_DISPLAY) && (vpos < V_DISPLAY);

  // =========================================================
  // Probe inputs: synchronisers and toggle detection (CH0 = ui[6], CH1 = ui[7])
  // =========================================================
  reg [1:0] probe_s1, probe_s2, probe_prev;
  reg [1:0] toggled, toggled_shown;

  always @(posedge clk) begin
    if (!rst_n) begin
      probe_s1      <= 2'd0;
      probe_s2      <= 2'd0;
      probe_prev    <= 2'd0;
      toggled       <= 2'd0;
      toggled_shown <= 2'd0;
    end else begin
      probe_s1   <= ui_in[7:6];
      probe_s2   <= probe_s1;
      probe_prev <= probe_s2;
      if (frame_end) begin
        toggled_shown <= toggled | (probe_s2 ^ probe_prev);
        toggled       <= 2'd0;
      end else begin
        toggled <= toggled | (probe_s2 ^ probe_prev);
      end
    end
  end

  // =========================================================
  // Frequency meter on CH0 (1 s gate = 60 frames)
  // =========================================================
  wire       rise = probe_s2[0] & ~probe_prev[0];
  reg [15:0] edge_count;
  reg [15:0] freq;
  reg        overflow;
  reg        count_full;
  reg [5:0]  gate;

  always @(posedge clk) begin
    if (!rst_n) begin
      edge_count <= 16'd0;
      freq       <= 16'd0;
      overflow   <= 1'b0;
      count_full <= 1'b0;
      gate       <= 6'd0;
    end else if (frame_end && gate == 6'd59) begin
      gate       <= 6'd0;
      freq       <= edge_count;
      overflow   <= count_full;
      edge_count <= 16'd0;
      count_full <= 1'b0;
    end else begin
      if (frame_end) gate <= gate + 6'd1;
      if (rise) begin
        if (edge_count == 16'hFFFF) count_full <= 1'b1;
        else edge_count <= edge_count + 16'd1;
      end
    end
  end

  // =========================================================
  // Signal generator
  // =========================================================
  reg [15:0] div;
  always @(posedge clk) begin
    if (!rst_n) div <= 16'd0;
    else        div <= div + 16'd1;
  end

  reg gen_out;
  always @(*) begin
    case (ui_in[5:4])
      2'b00:   gen_out = div[9];
      2'b01:   gen_out = div[11];
      2'b10:   gen_out = div[13];
      default: gen_out = div[15];
    endcase
  end

  // =========================================================
  // VGA pixels (RRGGBB)
  // =========================================================
  localparam [5:0] BLACK = 6'b000000, WHITE = 6'b111111, RED = 6'b110000,
                   GREEN = 6'b001100, YELLOW = 6'b111100, DKBLUE = 6'b000001,
                   GREY  = 6'b010101;

  wire [5:0] plasma = (hpos[8:3] ^ vpos[8:3]) + frame[7:2];
  wire [5:0] bars   = {hpos[9], hpos[9], hpos[8], hpos[8], hpos[7], hpos[7]};

  // Logic probe: top half = CH0, bottom half = CH1
  wire band        = (vpos >= 10'd240);
  wire band_level  = band ? probe_s2[1] : probe_s2[0];
  wire band_toggle = band ? toggled_shown[1] : toggled_shown[0];
  wire band_edge   = (vpos == 10'd239);

  reg [5:0] probe_px;
  always @(*) begin
    if (band_edge)          probe_px = WHITE;
    else if (hpos < 10'd64) probe_px = (band_toggle && frame[3]) ? YELLOW : GREY;
    else                    probe_px = band_level ? GREEN : RED;
  end

  // Frequency meter: 16 binary blocks (MSB left), red bar = overflow
  wire       in_blocks = (hpos >= 10'd64) && (hpos < 10'd576) &&
                         (vpos >= 10'd192) && (vpos < 10'd288);
  wire [9:0] bx        = hpos - 10'd64;
  wire [3:0] bit_idx   = 4'd15 - bx[8:5];
  wire       block_gap = (bx[4:0] < 5'd3);
  wire       in_ovf    = (vpos >= 10'd320) && (vpos < 10'd336) &&
                         (hpos >= 10'd64) && (hpos < 10'd576);

  reg [5:0] freq_px;
  always @(*) begin
    if (in_blocks && !block_gap) freq_px = freq[bit_idx] ? WHITE : DKBLUE;
    else if (in_ovf)             freq_px = overflow ? RED : BLACK;
    else                         freq_px = BLACK;
  end

  reg [5:0] colour;
  always @(*) begin
    case (ui_in[1:0])
      2'b00:   colour = plasma;
      2'b01:   colour = probe_px;
      2'b10:   colour = freq_px;
      default: colour = bars;
    endcase
  end

  wire [1:0] R = video_on ? colour[5:4] : 2'b00;
  wire [1:0] G = video_on ? colour[3:2] : 2'b00;
  wire [1:0] B = video_on ? colour[1:0] : 2'b00;

  assign uo_out = {hsync, B[0], G[0], R[0], vsync, B[1], G[1], R[1]};

  // =========================================================
  // UART receiver (8N1)
  // =========================================================
  wire [7:0] baud_div = ui_in[2] ? 8'd219 : 8'd25;  // 114.95 kbaud : 1.007 Mbaud

  reg [1:0] rx_sync;
  wire      rx = rx_sync[1];

  reg       rx_busy;
  reg [7:0] rx_cnt;
  reg [3:0] rx_bit;
  reg [7:0] rx_shift;
  reg       rx_valid;
  reg [7:0] rx_byte;

  always @(posedge clk) begin
    if (!rst_n) begin
      rx_sync  <= 2'b11;
      rx_busy  <= 1'b0;
      rx_cnt   <= 8'd0;
      rx_bit   <= 4'd0;
      rx_shift <= 8'd0;
      rx_valid <= 1'b0;
      rx_byte  <= 8'd0;
    end else begin
      rx_sync  <= {rx_sync[0], ui_in[3]};
      rx_valid <= 1'b0;

      if (!rx_busy) begin
        if (!rx) begin
          rx_busy <= 1'b1;
          rx_cnt  <= {1'b0, baud_div[7:1]};
          rx_bit  <= 4'd0;
        end
      end else if (rx_cnt != 8'd0) begin
        rx_cnt <= rx_cnt - 8'd1;
      end else begin
        rx_cnt <= baud_div - 8'd1;
        if (rx_bit == 4'd0) begin
          if (rx) rx_busy <= 1'b0;
          else    rx_bit  <= 4'd1;
        end else if (rx_bit <= 4'd8) begin
          rx_shift <= {rx, rx_shift[7:1]};
          rx_bit   <= rx_bit + 4'd1;
        end else begin
          rx_busy <= 1'b0;
          if (rx) begin
            rx_valid <= 1'b1;
            rx_byte  <= rx_shift;
          end
        end
      end
    end
  end

  // =========================================================
  // Byte protocol: command / data / escape
  // =========================================================
  reg       dc_mode;
  reg       escaped;
  reg       push;
  reg [7:0] push_byte;
  reg       push_dc;

  always @(posedge clk) begin
    if (!rst_n) begin
      dc_mode   <= 1'b0;
      escaped   <= 1'b0;
      push      <= 1'b0;
      push_byte <= 8'd0;
      push_dc   <= 1'b0;
    end else begin
      push <= 1'b0;
      if (rx_valid) begin
        if (escaped) begin
          escaped   <= 1'b0;
          push      <= 1'b1;
          push_byte <= rx_byte;
          push_dc   <= dc_mode;
        end else if (rx_byte == 8'h7D) begin
          escaped <= 1'b1;
        end else if (rx_byte == 8'h7E) begin
          dc_mode <= 1'b0;
        end else if (rx_byte == 8'h7F) begin
          dc_mode <= 1'b1;
        end else begin
          push      <= 1'b1;
          push_byte <= rx_byte;
          push_dc   <= dc_mode;
        end
      end
    end
  end

  // =========================================================
  // SPI transmitter to the OLED (mode 0, MSB first, clk / 4)
  // =========================================================
  reg       spi_active;
  reg [7:0] spi_shift;
  reg [2:0] spi_bit;
  reg [1:0] spi_phase;
  reg       spi_sck;
  reg       spi_cs_n;
  reg       spi_dc;

  always @(posedge clk) begin
    if (!rst_n) begin
      spi_active <= 1'b0;
      spi_shift  <= 8'd0;
      spi_bit    <= 3'd0;
      spi_phase  <= 2'd0;
      spi_sck    <= 1'b0;
      spi_cs_n   <= 1'b1;
      spi_dc     <= 1'b0;
    end else if (!spi_active) begin
      spi_sck <= 1'b0;
      if (push) begin
        spi_active <= 1'b1;
        spi_shift  <= push_byte;
        spi_dc     <= push_dc;
        spi_bit    <= 3'd7;
        spi_phase  <= 2'd0;
        spi_cs_n   <= 1'b0;
      end else begin
        spi_cs_n <= 1'b1;
      end
    end else begin
      spi_phase <= spi_phase + 2'd1;
      case (spi_phase)
        2'd1: spi_sck <= 1'b1;
        2'd3: begin
          spi_sck <= 1'b0;
          if (spi_bit == 3'd0) begin
            spi_active <= 1'b0;
          end else begin
            spi_bit   <= spi_bit - 3'd1;
            spi_shift <= {spi_shift[6:0], 1'b0};
          end
        end
        default: ;
      endcase
    end
  end


  // =========================================================
  // UART transmitter: frequency report once per second
  // =========================================================
  reg        tx_send;    // start a report (one clock)
  reg        tx_busy;
  reg [2:0]  tx_idx;     // which of the 7 characters
  reg [3:0]  tx_bitn;    // 0 = start, 1..8 = data, 9 = stop
  reg [7:0]  tx_cnt;
  reg        tx_line;
  reg [15:0] tx_val;
  reg        tx_ovf;

  always @(posedge clk) begin
    if (!rst_n) tx_send <= 1'b0;
    else        tx_send <= frame_end && gate == 6'd59;
  end

  function [7:0] hexc(input [3:0] n);
    hexc = (n < 4'd10) ? (8'h30 + {4'd0, n}) : (8'h37 + {4'd0, n});
  endfunction

  reg [7:0] tx_char;
  always @(*) begin
    case (tx_idx)
      3'd0:    tx_char = tx_ovf ? 8'h4F : 8'h46;  // 'O' or 'F'
      3'd1:    tx_char = hexc(tx_val[15:12]);
      3'd2:    tx_char = hexc(tx_val[11:8]);
      3'd3:    tx_char = hexc(tx_val[7:4]);
      3'd4:    tx_char = hexc(tx_val[3:0]);
      3'd5:    tx_char = 8'h0D;
      default: tx_char = 8'h0A;
    endcase
  end

  always @(posedge clk) begin
    if (!rst_n) begin
      tx_busy <= 1'b0;
      tx_idx  <= 3'd0;
      tx_bitn <= 4'd0;
      tx_cnt  <= 8'd0;
      tx_line <= 1'b1;
      tx_val  <= 16'd0;
      tx_ovf  <= 1'b0;
    end else if (!tx_busy) begin
      tx_line <= 1'b1;
      if (tx_send) begin
        tx_busy <= 1'b1;
        tx_val  <= freq;
        tx_ovf  <= overflow;
        tx_idx  <= 3'd0;
        tx_bitn <= 4'd0;
        tx_cnt  <= baud_div - 8'd1;
        tx_line <= 1'b0;  // start bit
      end
    end else if (tx_cnt != 8'd0) begin
      tx_cnt <= tx_cnt - 8'd1;
    end else begin
      tx_cnt <= baud_div - 8'd1;
      if (tx_bitn == 4'd9) begin
        if (tx_idx == 3'd6) begin
          tx_busy <= 1'b0;
          tx_line <= 1'b1;
        end else begin
          tx_idx  <= tx_idx + 3'd1;
          tx_bitn <= 4'd0;
          tx_line <= 1'b0;  // next start bit
        end
      end else begin
        tx_bitn <= tx_bitn + 4'd1;
        tx_line <= (tx_bitn == 4'd8) ? 1'b1 : tx_char[tx_bitn[2:0]];
      end
    end
  end

  // =========================================================
  // Audio probe on CH0
  // =========================================================
  wire audio = toggled_shown[0] ? div[14] : (probe_s2[0] ? div[12] : 1'b0);

  // uio: [0] CS, [1] MOSI, [2] UART TX, [3] SCK, [4] D/C, [5] RES, [6] generator, [7] audio
  assign uio_out = {audio, gen_out, rst_n, spi_dc, spi_sck, tx_line, spi_shift[7], spi_cs_n};
  assign uio_oe  = 8'b1111_1111;

  wire _unused = &{ena, uio_in, 1'b0};

endmodule
