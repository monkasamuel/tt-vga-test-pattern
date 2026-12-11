/*
 * VGA test pattern for Tiny Tapeout
 * 640x480 @ 60 Hz, needs a ~25 MHz clock (25.175 MHz ideal).
 * Output on uo_out uses the Tiny VGA PMOD pin order.
 *
 * ui_in[1:0] selects the pattern:
 *   00 = animated XOR plasma
 *   01 = colour bars
 *   10 = checkerboard
 *   11 = moving diagonal stripes
 */

`default_nettype none

module tt_um_monkasamuel_vga_test_pattern (
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    input  wire       ena,      // always 1 when the design is powered
    input  wire       clk,      // clock
    input  wire       rst_n     // reset_n - low to reset
);

  // ---------------- VGA timing (640x480 @ 60 Hz) ----------------
  localparam H_DISPLAY = 640, H_FRONT = 16, H_SYNC = 96, H_BACK = 48;
  localparam V_DISPLAY = 480, V_FRONT = 10, V_SYNC = 2,  V_BACK = 33;
  localparam H_TOTAL = H_DISPLAY + H_FRONT + H_SYNC + H_BACK;  // 800
  localparam V_TOTAL = V_DISPLAY + V_FRONT + V_SYNC + V_BACK;  // 525

  reg [9:0] hpos;
  reg [9:0] vpos;
  reg [7:0] frame;

  wire h_end = (hpos == H_TOTAL - 1);
  wire v_end = (vpos == V_TOTAL - 1);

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

  // Sync pulses are active low for 640x480
  wire hsync = ~((hpos >= H_DISPLAY + H_FRONT) && (hpos < H_DISPLAY + H_FRONT + H_SYNC));
  wire vsync = ~((vpos >= V_DISPLAY + V_FRONT) && (vpos < V_DISPLAY + V_FRONT + V_SYNC));
  wire video_on = (hpos < H_DISPLAY) && (vpos < V_DISPLAY);

  // ---------------- Patterns (6-bit colour: RRGGBB) ----------------
  wire [5:0] plasma  = (hpos[8:3] ^ vpos[8:3]) + frame[7:2];
  wire [5:0] bars    = {hpos[9], hpos[9], hpos[8], hpos[8], hpos[7], hpos[7]};
  wire [5:0] checks = (hpos[5] ^ vpos[5]) ? 6'b111111 : 6'b000011;
  wire [9:0] diag    = hpos + vpos + {frame, 2'b00};
  wire [5:0] stripes = {diag[6:5], diag[7:6], diag[8:7]};

  reg [5:0] colour;
  always @(*) begin
    case (ui_in[1:0])
      2'b00:   colour = plasma;
      2'b01:   colour = bars;
      2'b10:   colour = checks;
      default: colour = stripes;
    endcase
  end

  wire [1:0] R = video_on ? colour[5:4] : 2'b00;
  wire [1:0] G = video_on ? colour[3:2] : 2'b00;
  wire [1:0] B = video_on ? colour[1:0] : 2'b00;

  // Tiny VGA PMOD pin order
  assign uo_out = {hsync, B[0], G[0], R[0], vsync, B[1], G[1], R[1]};

  // Bidirectional pins unused
  assign uio_out = 8'b0;
  assign uio_oe  = 8'b0;

  // Avoid unused-signal warnings
  wire _unused = &{ena, uio_in, ui_in[7:2], 1'b0};

endmodule
