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
    input wire spectrum_commit,
    input wire [11:0] h_active,
    input wire [11:0] v_active,
    input wire [4:0] callsign_length,
    input wire [4:0] frequency_length,
    input wire [4:0] alert_length,
    input wire spectrum_enable,
    input wire normal_display_enable,
    input wire passband_enable,
    input wire [9:0] passband_left,
    input wire [9:0] passband_right,
    input wire notch_enable,
    input wire [9:0] notch_position,
    input wire [9:0] notch_left,
    input wire [9:0] notch_right,
    input wire contour_enable,
    input wire [9:0] contour_position,
    input wire [9:0] contour_width,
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
    output reg [11:0] alert_top = 0,
    output reg [11:0] status_left = 12'd16,
    output reg [11:0] status_top = 12'd4,
    output reg spectrum_display_enable = 0,
    output reg [11:0] spectrum_left = 12'd64,
    output reg [11:0] spectrum_top = 12'd584,
    output reg [11:0] spectrum_height = 12'd72,
    output reg [11:0] spectrum_right = 12'd1216,
    output reg [11:0] spectrum_scale_top = 12'd656,
    output reg [11:0] spectrum_filter_top = 12'd684,
    output reg [11:0] scale_x0 = 12'd64,
    output reg [11:0] scale_x05 = 12'd208,
    output reg [11:0] scale_x1 = 12'd352,
    output reg [11:0] scale_x15 = 12'd496,
    output reg [11:0] scale_x2 = 12'd640,
    output reg [11:0] scale_x25 = 12'd784,
    output reg [11:0] scale_x3 = 12'd928,
    output reg [11:0] scale_x35 = 12'd1072,
    output reg [11:0] scale_x4 = 12'd1204,
    output reg [11:0] grid_x0 = 12'd64,
    output reg [11:0] grid_x05 = 12'd208,
    output reg [11:0] grid_x1 = 12'd352,
    output reg [11:0] grid_x15 = 12'd496,
    output reg [11:0] grid_x2 = 12'd640,
    output reg [11:0] grid_x25 = 12'd784,
    output reg [11:0] grid_x3 = 12'd928,
    output reg [11:0] grid_x35 = 12'd1072,
    output reg [11:0] grid_x4 = 12'd1215,
    output reg [11:0] grid_y0 = 12'd584,
    output reg [11:0] grid_y1 = 12'd602,
    output reg [11:0] grid_y2 = 12'd620,
    output reg [11:0] grid_y3 = 12'd638,
    output reg [11:0] grid_y4 = 12'd655,
    output reg [11:0] width_label_x = 12'd64,
    output reg [11:0] width_value_x = 12'd132,
    output reg [11:0] shift_label_x = 12'd352,
    output reg [11:0] shift_value_x = 12'd420,
    output reg [11:0] notch_label_x = 12'd640,
    output reg [11:0] notch_value_x = 12'd708,
    output reg [11:0] contour_label_x = 12'd928,
    output reg [11:0] contour_value_x = 12'd1020,
    output reg [11:0] separator_x0 = 12'd336,
    output reg [11:0] separator_x1 = 12'd624,
    output reg [11:0] separator_x2 = 12'd912,
    output reg spectrum_passband_enable = 0,
    output reg [11:0] passband_x_left = 12'd64,
    output reg [11:0] passband_x_right = 12'd1216,
    output reg spectrum_notch_enable = 0,
    output reg [11:0] notch_x = 12'd640,
    output reg [11:0] notch_x_left = 12'd634,
    output reg [11:0] notch_x_right = 12'd646,
    output reg spectrum_contour_enable = 0,
    output reg [11:0] contour_x = 12'd640,
    output reg [11:0] contour_x_left = 12'd608,
    output reg [11:0] contour_x_right = 12'd672,
    output reg [11:0] status_panel_clip_left = 12'd16,
    output reg [11:0] status_panel_clip_top = 12'd16,
    output reg [11:0] status_panel_clip_right = 12'd1040,
    output reg [11:0] status_panel_clip_bottom = 12'd208
);
    localparam [11:0] LOGO_CORNER_SIZE = 12'd150;
    localparam [11:0] LOGO_CENTER_SIZE = 12'd600;
    localparam [11:0] BOX_HEIGHT = 12'd160;
    reg spectrum_enable_committed = 0;

    function [11:0] spectrum_x_from_index;
        input [10:0] index;
        reg [13:0] scaled_index;
        reg [11:0] x_value;
        begin
            scaled_index = index * 14'd9;
            x_value = 12'd64 + (scaled_index >> 3);
            if (x_value < 12'd64)
                spectrum_x_from_index = 12'd64;
            else if (x_value > 12'd1216)
                spectrum_x_from_index = 12'd1216;
            else
                spectrum_x_from_index = x_value;
        end
    endfunction

    wire [10:0] contour_low_index =
        contour_position > contour_width
            ? {1'b0, contour_position} - {1'b0, contour_width}
            : 11'd0;
    wire [10:0] contour_high_sum =
        {1'b0, contour_position} + {1'b0, contour_width};
    wire [10:0] contour_high_index =
        contour_high_sum > 11'd1024 ? 11'd1024 : contour_high_sum;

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
            status_left <= 12'd16;
            status_top <= 12'd4;
            status_panel_clip_left <= 12'd16;
            status_panel_clip_top <= 12'd16;
            if (s2_corner && s2_logo_left <= 12'd1040)
                status_panel_clip_right <= s2_logo_left == 0 ? 12'd0 : s2_logo_left - 12'd1;
            else
                status_panel_clip_right <= 12'd1040;
            if (!s2_corner && s2_logo_top < s2_alert_top && s2_logo_top < 12'd208)
                status_panel_clip_bottom <= s2_logo_top;
            else if (s2_alert_top < 12'd208)
                status_panel_clip_bottom <= s2_alert_top;
            else
                status_panel_clip_bottom <= 12'd208;
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            spectrum_enable_committed <= 0;
            spectrum_display_enable <= 0;
            spectrum_left <= 12'd64;
            spectrum_top <= 12'd584;
            spectrum_height <= 12'd72;
            spectrum_right <= 12'd1216;
            spectrum_scale_top <= 12'd656;
            spectrum_filter_top <= 12'd684;
            scale_x0 <= 12'd64;
            scale_x05 <= 12'd208;
            scale_x1 <= 12'd352;
            scale_x15 <= 12'd496;
            scale_x2 <= 12'd640;
            scale_x25 <= 12'd784;
            scale_x3 <= 12'd928;
            scale_x35 <= 12'd1072;
            scale_x4 <= 12'd1204;
            grid_x0 <= 12'd64;
            grid_x05 <= 12'd208;
            grid_x1 <= 12'd352;
            grid_x15 <= 12'd496;
            grid_x2 <= 12'd640;
            grid_x25 <= 12'd784;
            grid_x3 <= 12'd928;
            grid_x35 <= 12'd1072;
            grid_x4 <= 12'd1215;
            grid_y0 <= 12'd584;
            grid_y1 <= 12'd602;
            grid_y2 <= 12'd620;
            grid_y3 <= 12'd638;
            grid_y4 <= 12'd655;
            width_label_x <= 12'd64;
            width_value_x <= 12'd132;
            shift_label_x <= 12'd352;
            shift_value_x <= 12'd420;
            notch_label_x <= 12'd640;
            notch_value_x <= 12'd708;
            contour_label_x <= 12'd928;
            contour_value_x <= 12'd1020;
            separator_x0 <= 12'd336;
            separator_x1 <= 12'd624;
            separator_x2 <= 12'd912;
            spectrum_passband_enable <= 0;
            passband_x_left <= 12'd64;
            passband_x_right <= 12'd1216;
            spectrum_notch_enable <= 0;
            notch_x <= 12'd640;
            notch_x_left <= 12'd634;
            notch_x_right <= 12'd646;
            spectrum_contour_enable <= 0;
            contour_x <= 12'd640;
            contour_x_left <= 12'd608;
            contour_x_right <= 12'd672;
        end else if (spectrum_commit) begin
            spectrum_enable_committed <= spectrum_enable;
            spectrum_display_enable <= spectrum_enable && normal_display_enable;
            spectrum_passband_enable <= passband_enable;
            passband_x_left <= spectrum_x_from_index({1'b0, passband_left});
            passband_x_right <= spectrum_x_from_index({1'b0, passband_right});
            spectrum_notch_enable <= notch_enable;
            notch_x <= spectrum_x_from_index({1'b0, notch_position});
            notch_x_left <= spectrum_x_from_index({1'b0, notch_left});
            notch_x_right <= spectrum_x_from_index({1'b0, notch_right});
            spectrum_contour_enable <= contour_enable;
            contour_x <= spectrum_x_from_index({1'b0, contour_position});
            contour_x_left <= spectrum_x_from_index(contour_low_index);
            contour_x_right <= spectrum_x_from_index(contour_high_index);
        end else if (vblank) begin
            spectrum_display_enable <=
                spectrum_enable_committed && normal_display_enable;
        end
    end
endmodule

`default_nettype wire

`default_nettype none

module waterfall_scale_layout (
    input wire clk, input wire reset, input wire vblank,
    input wire [11:0] graph_left, graph_right,
    input wire [4:0] middle_length, right_length,
    output reg [11:0] x0 = 12'd64,
    output reg [11:0] x1 = 12'd640,
    output reg [11:0] x2 = 12'd1216
);
    wire [11:0] middle_half_width =
        ({7'b0, middle_length} << 2) + ({7'b0, middle_length} << 1);
    wire [11:0] right_width =
        ({7'b0, right_length} << 3) + ({7'b0, right_length} << 2);
    always @(posedge clk) begin
        if (reset) begin
            x0 <= 12'd64; x1 <= 12'd640; x2 <= 12'd1216;
        end else if (vblank) begin
            x0 <= graph_left;
            x1 <= graph_left + 12'd576 - middle_half_width;
            x2 <= graph_right - right_width;
        end
    end
endmodule

`default_nettype wire

`default_nettype none

// Host positions use signed Q16.16 fractions of the 1152-pixel RF range.
module waterfall_overlay_layout #(
    parameter integer CENTER_LINE_WIDTH = 3,
    parameter integer EDGE_LINE_WIDTH = 2
) (
    input wire clk, input wire reset, input wire vblank,
    input wire [3:0] flags,
    input wire [31:0] center, left, right,
    input wire [11:0] graph_left, graph_right,
    output reg center_visible = 0,
    output reg left_visible = 0,
    output reg right_visible = 0,
    output reg shade_visible = 0,
    output reg [CENTER_LINE_WIDTH*12-1:0] center_pixels = 0,
    output reg [EDGE_LINE_WIDTH*12-1:0] left_pixels = 0,
    output reg [EDGE_LINE_WIDTH*12-1:0] right_pixels = 0
);
    function [16:0] clamp;
        input [31:0] position;
        begin
            if ($signed(position) < 0) clamp = 0;
            else if ($signed(position) > 32'sd65536) clamp = 17'd65536;
            else clamp = position[16:0];
        end
    endfunction

    function in_range;
        input [31:0] position;
        begin
            in_range = $signed(position) >= 0 && $signed(position) <= 32'sd65536;
        end
    endfunction

    function [11:0] scaled_position;
        input [31:0] position;
        reg [27:0] value, scaled;
        begin
            value = {11'b0, clamp(position)};
            scaled = (value << 10) + (value << 7) - value;
            scaled_position = scaled[27:16];
        end
    endfunction

    function [11:0] clipped_pixel;
        input [11:0] position;
        input [11:0] minimum;
        input [11:0] maximum;
        input integer offset;
        integer candidate;
        begin
            candidate = position;
            candidate = candidate + offset;
            if (candidate < minimum) candidate = minimum;
            if (candidate > maximum) candidate = maximum;
            clipped_pixel = candidate[11:0];
        end
    endfunction

    reg [11:0] center_scaled = 0, left_scaled = 0, right_scaled = 0;
    reg [11:0] graph_left_s1 = 0, graph_right_s1 = 0;
    reg [11:0] center_position_x = 0, left_position_x = 0, right_position_x = 0;
    reg [11:0] graph_left_s2 = 0, graph_right_s2 = 0;
    reg [3:0] visible_s1 = 0, visible_s2 = 0;
    integer pixel_index;

    always @(posedge clk) begin
        if (reset) begin
            center_scaled <= 0; left_scaled <= 0; right_scaled <= 0;
            graph_left_s1 <= 0; graph_right_s1 <= 0;
            center_position_x <= 0; left_position_x <= 0; right_position_x <= 0;
            graph_left_s2 <= 0; graph_right_s2 <= 0;
            visible_s1 <= 0; visible_s2 <= 0;
            center_visible <= 0; left_visible <= 0; right_visible <= 0;
            shade_visible <= 0;
            center_pixels <= 0; left_pixels <= 0; right_pixels <= 0;
        end else begin
            center_scaled <= scaled_position(center);
            left_scaled <= scaled_position(left);
            right_scaled <= scaled_position(right);
            graph_left_s1 <= graph_left;
            graph_right_s1 <= graph_right;
            visible_s1 <= {
                flags[3] && $signed(left) <= $signed(right) &&
                    $signed(right) >= 0 && $signed(left) <= 32'sd65536,
                flags[2] && in_range(right), flags[1] && in_range(left),
                flags[0] && in_range(center)
            };
            center_position_x <= graph_left_s1 + center_scaled;
            left_position_x <= graph_left_s1 + left_scaled;
            right_position_x <= graph_left_s1 + right_scaled;
            graph_left_s2 <= graph_left_s1;
            graph_right_s2 <= graph_right_s1;
            visible_s2 <= visible_s1;
            if (vblank) begin
                for (pixel_index = 0; pixel_index < CENTER_LINE_WIDTH; pixel_index = pixel_index + 1) begin
                    if (pixel_index == CENTER_LINE_WIDTH / 2)
                        center_pixels[pixel_index*12 +: 12] <= center_position_x;
                    else
                        center_pixels[pixel_index*12 +: 12] <= clipped_pixel(
                            center_position_x,
                            graph_left_s2, graph_right_s2 - 1'b1,
                            pixel_index - CENTER_LINE_WIDTH / 2);
                end
                for (pixel_index = 0; pixel_index < EDGE_LINE_WIDTH; pixel_index = pixel_index + 1) begin
                    if (pixel_index == EDGE_LINE_WIDTH / 2) begin
                        left_pixels[pixel_index*12 +: 12] <= left_position_x;
                        right_pixels[pixel_index*12 +: 12] <= right_position_x;
                    end else begin
                        left_pixels[pixel_index*12 +: 12] <= clipped_pixel(
                            left_position_x,
                            graph_left_s2, graph_right_s2 - 1'b1,
                            pixel_index - EDGE_LINE_WIDTH / 2);
                        right_pixels[pixel_index*12 +: 12] <= clipped_pixel(
                            right_position_x,
                            graph_left_s2, graph_right_s2 - 1'b1,
                            pixel_index - EDGE_LINE_WIDTH / 2);
                    end
                end
                {shade_visible, right_visible, left_visible, center_visible} <= visible_s2;
            end
        end
    end
endmodule

`default_nettype wire
