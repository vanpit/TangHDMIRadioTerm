`default_nettype none

// Layout engine: computes every interface coordinate, size and scale in a
// short registered pipeline that runs outside the per-pixel path, then
// commits the results to the display registers only during vertical blanking
// (or reset). The per-pixel renderers therefore only ever compare against
// stable registered values, and a frame never mixes two layouts.
module video_layout(
    input wire clk,
    input wire reset,
    input wire vblank,
    input wire [11:0] h_active,
    input wire [11:0] v_active,
    input wire [4:0] callsign_length,
    input wire [4:0] frequency_length,
    input wire [4:0] alert_length,
    // Committed geometry. Initial values describe the cleared 1280x720 state;
    // any other mode is committed during the reset that accompanies power-up.
    output reg font_scale_16 = 0,
    output reg [4:0] text_length = 0,
    output reg [4:0] freq_length = 0,
    output reg [4:0] alert_text_length = 0,
    output reg logo_corner = 0,
    output reg [11:0] logo_left = 12'd340,
    output reg [11:0] logo_top = 12'd60,
    output reg [11:0] logo_size = 12'd600,
    output reg box_enable = 0,
    output reg [11:0] box_left = 0,
    output reg [11:0] box_top = 12'd280,
    output reg [11:0] box_width = 0,
    output reg [11:0] text_left = 0,
    output reg [11:0] text_top = 0,
    output reg [11:0] glyph_height = 12'd56,
    output reg [11:0] freq_left = 0,
    output reg [11:0] freq_top = 0,
    output reg [11:0] freq_height = 12'd28,
    output reg [11:0] alert_left = 0,
    output reg [11:0] alert_top = 0
);
    localparam [11:0] LOGO_CORNER_SIZE = 12'd150;
    localparam [11:0] LOGO_CENTER_SIZE = 12'd600;
    localparam [11:0] BOX_HEIGHT = 12'd160;

    // Stage 1: widths and sizes (constant multiplies become shift-adds).
    wire [11:0] box_width_2x = callsign_length * 12'd96 + 12'd48;
    wire scale16_c = callsign_length != 0 && box_width_2x <= h_active;

    reg s1_scale16 = 0;
    reg s1_corner = 0;
    reg [4:0] s1_text_length = 0;
    reg [4:0] s1_freq_length = 0;
    reg [4:0] s1_alert_length = 0;
    reg [11:0] s1_box_width = 0;
    reg [11:0] s1_glyph_height = 12'd56;
    reg [11:0] s1_freq_width = 0;
    reg [11:0] s1_alert_width = 0;
    reg [11:0] s1_freq_height = 12'd28;
    reg [11:0] s1_logo_size = LOGO_CENTER_SIZE;

    always @(posedge clk) begin
        s1_scale16 <= scale16_c;
        s1_corner <= callsign_length != 0;
        s1_text_length <= callsign_length;
        s1_freq_length <= frequency_length;
        s1_alert_length <= alert_length;
        s1_box_width <= scale16_c ? box_width_2x
                                  : callsign_length * 12'd48 + 12'd48;
        s1_glyph_height <= scale16_c ? 12'd112 : 12'd56;
        s1_freq_width <= scale16_c ? frequency_length * 12'd48
                                   : frequency_length * 12'd24;
        s1_alert_width <= scale16_c ? alert_length * 12'd48
                                    : alert_length * 12'd24;
        s1_freq_height <= scale16_c ? 12'd56 : 12'd28;
        s1_logo_size <= callsign_length != 0 ? LOGO_CORNER_SIZE
                                             : LOGO_CENTER_SIZE;
    end

    // Stage 2: positions derived from the stage-1 sizes.
    reg s2_scale16 = 0;
    reg s2_corner = 0;
    reg [4:0] s2_text_length = 0;
    reg [4:0] s2_freq_length = 0;
    reg [4:0] s2_alert_length = 0;
    reg [11:0] s2_logo_left = 12'd340;
    reg [11:0] s2_logo_top = 12'd60;
    reg [11:0] s2_logo_size = LOGO_CENTER_SIZE;
    reg [11:0] s2_box_left = 0;
    reg [11:0] s2_box_top = 12'd280;
    reg [11:0] s2_box_width = 0;
    reg [11:0] s2_text_left = 0;
    reg [11:0] s2_text_top = 0;
    reg [11:0] s2_glyph_height = 12'd56;
    reg [11:0] s2_freq_left = 0;
    reg [11:0] s2_freq_top = 0;
    reg [11:0] s2_freq_height = 12'd28;
    reg [11:0] s2_alert_left = 0;
    reg [11:0] s2_alert_top = 0;

    wire [11:0] box_top_c = (v_active - BOX_HEIGHT) >> 1;
    wire [11:0] box_left_c = (h_active - s1_box_width) >> 1;

    always @(posedge clk) begin
        s2_scale16 <= s1_scale16;
        s2_corner <= s1_corner;
        s2_text_length <= s1_text_length;
        s2_freq_length <= s1_freq_length;
        s2_alert_length <= s1_alert_length;
        s2_logo_size <= s1_logo_size;
        s2_logo_left <= s1_corner ? h_active - LOGO_CORNER_SIZE - 12'd16
                                  : (h_active - s1_logo_size) >> 1;
        s2_logo_top <= s1_corner ? 12'd16
                                 : (v_active - s1_logo_size) >> 1;
        s2_box_left <= box_left_c;
        s2_box_top <= box_top_c;
        s2_box_width <= s1_box_width;
        s2_text_left <= box_left_c + 12'd32;
        s2_text_top <= box_top_c + ((BOX_HEIGHT - s1_glyph_height) >> 1);
        s2_glyph_height <= s1_glyph_height;
        s2_freq_left <= (h_active - s1_freq_width) >> 1;
        s2_freq_top <= box_top_c + BOX_HEIGHT + (s1_freq_height >> 1);
        s2_freq_height <= s1_freq_height;
        s2_alert_left <= (h_active - s1_alert_width) >> 1;
        s2_alert_top <= box_top_c - s1_freq_height - (s1_freq_height >> 1);
    end

    // Commit during vertical blanking or reset, never inside the active frame.
    always @(posedge clk) begin
        if (reset || vblank) begin
            font_scale_16 <= s2_scale16;
            text_length <= s2_text_length;
            freq_length <= s2_freq_length;
            alert_text_length <= s2_alert_length;
            logo_corner <= s2_corner;
            logo_left <= s2_logo_left;
            logo_top <= s2_logo_top;
            logo_size <= s2_logo_size;
            box_enable <= s2_text_length != 0;
            box_left <= s2_box_left;
            box_top <= s2_box_top;
            box_width <= s2_box_width;
            text_left <= s2_text_left;
            text_top <= s2_text_top;
            glyph_height <= s2_glyph_height;
            freq_left <= s2_freq_left;
            freq_top <= s2_freq_top;
            freq_height <= s2_freq_height;
            alert_left <= s2_alert_left;
            alert_top <= s2_alert_top;
        end
    end
endmodule

`default_nettype wire
