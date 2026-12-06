`default_nettype none

// Video top level: timing, layout engine, renderers and final composition.
// Geometry is computed by video_layout outside the per-pixel path and
// committed during vertical blanking; the renderers track screen positions
// with counters, so the per-pixel logic contains no multiplies or divides.
//
// PIPELINE_DELAY sets the total latency in clock cycles from the x/y
// counters to the registered hsync/vsync/active/rgb outputs. The logo
// sampling pipeline needs 11 cycles, which is the minimum (and default).
module video #(
    parameter PIPELINE_DELAY = 11
)(
    input wire clk,
    input wire reset,
    input wire [11:0] h_active,
    input wire [11:0] h_total,
    input wire [11:0] h_sync_start,
    input wire [11:0] h_sync_end,
    input wire h_sync_positive,
    input wire [11:0] v_active,
    input wire [11:0] v_total,
    input wire [11:0] v_sync_start,
    input wire [11:0] v_sync_end,
    input wire v_sync_positive,
    input wire [127:0] callsign,
    input wire [4:0] callsign_length,
    input wire [127:0] callsign_colors,
    input wire [127:0] frequency,
    input wire [4:0] frequency_length,
    input wire [23:0] frequency_color,
    input wire [127:0] alert,
    input wire [4:0] alert_length,
    input wire [23:0] alert_color,
    input wire alert_phase,
    input wire packet_ready_toggle,
    output reg packet_ack_toggle = 0,
    output reg [0:0] spectrum_read_bank = 0,
    input wire spectrum_config_toggle,
    output reg spectrum_config_ack_toggle = 0,
    input wire spectrum_enable,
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
    input wire [127:0] width_text,
    input wire [4:0] width_length,
    input wire [127:0] shift_text,
    input wire [4:0] shift_length,
    input wire [127:0] notch_text,
    input wire [4:0] notch_text_length,
    input wire [127:0] contour_text,
    input wire [4:0] contour_text_length,
    output wire [10:0] spectrum_read_addr,
    input wire [7:0] spectrum_amplitude,
    input wire spectrum_fresh_frame,
    output reg hsync,
    output reg vsync,
    output reg active,
    output reg [23:0] rgb
);
    localparam N = PIPELINE_DELAY;
    localparam LOGO_STAGES = 11;

`ifndef SYNTHESIS
    initial if (PIPELINE_DELAY < LOGO_STAGES)
        $fatal(1, "video: PIPELINE_DELAY must be at least %0d", LOGO_STAGES);
`endif

    wire [11:0] x, y, x_next, y_next;
    wire line_start, line_end, vblank;
    wire hsync_now, vsync_now, active_now;

    video_timing timing (
        .clk(clk), .reset(reset),
        .h_active(h_active), .h_total(h_total),
        .h_sync_start(h_sync_start), .h_sync_end(h_sync_end),
        .h_sync_positive(h_sync_positive),
        .v_active(v_active), .v_total(v_total),
        .v_sync_start(v_sync_start), .v_sync_end(v_sync_end),
        .v_sync_positive(v_sync_positive),
        .x(x), .y(y), .x_next(x_next), .y_next(y_next),
        .line_start(line_start), .line_end(line_end), .vblank(vblank),
        .hsync_now(hsync_now), .vsync_now(vsync_now), .active_now(active_now)
    );

    wire font_scale_16, logo_corner, box_enable;
    wire [4:0] text_length, freq_length, alert_text_length;
    wire [11:0] logo_left, logo_top, logo_size;
    wire [11:0] box_left, box_top, box_width;
    wire [11:0] text_left, text_top, glyph_height;
    wire [11:0] freq_left, freq_top, freq_height;
    wire [11:0] alert_left, alert_top;
    wire spectrum_display_enable;
    wire [11:0] spectrum_left, spectrum_top, spectrum_height, spectrum_right;
    wire [11:0] spectrum_scale_top, spectrum_filter_top;
    wire [11:0] scale_x0, scale_x05, scale_x1, scale_x15, scale_x2;
    wire [11:0] scale_x25, scale_x3, scale_x35, scale_x4;
    wire [11:0] grid_x0, grid_x05, grid_x1, grid_x15, grid_x2;
    wire [11:0] grid_x25, grid_x3, grid_x35, grid_x4;
    wire [11:0] grid_y0, grid_y1, grid_y2, grid_y3, grid_y4;
    wire [11:0] width_label_x, width_value_x, shift_label_x, shift_value_x;
    wire [11:0] notch_label_x, notch_value_x, contour_label_x, contour_value_x;
    wire [11:0] separator_x0, separator_x1, separator_x2;
    reg spectrum_config_meta = 0;
    reg spectrum_config_sync = 0;
    reg spectrum_config_seen = 0;
    reg spectrum_enable_snapshot = 0;
    reg passband_enable_snapshot = 0;
    reg [9:0] passband_left_snapshot = 0;
    reg [9:0] passband_right_snapshot = 1023;
    reg notch_enable_snapshot = 0;
    reg [9:0] notch_position_snapshot = 512;
    reg [9:0] notch_left_snapshot = 508;
    reg [9:0] notch_right_snapshot = 516;
    reg contour_enable_snapshot = 0;
    reg [9:0] contour_position_snapshot = 512;
    reg [9:0] contour_width_snapshot = 64;
    reg [127:0] width_text_pixel = {16{8'h20}};
    reg [4:0] width_length_pixel = 0;
    reg [127:0] width_text_snapshot = {16{8'h20}};
    reg [4:0] width_length_snapshot = 0;
    reg [127:0] shift_text_pixel = {16{8'h20}};
    reg [4:0] shift_length_pixel = 0;
    reg [127:0] shift_text_snapshot = {16{8'h20}};
    reg [4:0] shift_length_snapshot = 0;
    reg [127:0] notch_text_pixel = {16{8'h20}};
    reg [4:0] notch_text_length_pixel = 0;
    reg [127:0] notch_text_snapshot = {16{8'h20}};
    reg [4:0] notch_text_length_snapshot = 0;
    reg [127:0] contour_text_pixel = {16{8'h20}};
    reg [4:0] contour_text_length_pixel = 0;
    reg [127:0] contour_text_snapshot = {16{8'h20}};
    reg [4:0] contour_text_length_snapshot = 0;
    reg spectrum_config_pending_pixel = 0;
    reg [1:0] spectrum_config_settle = 0;
    reg normal_mode_meta = 0;
    reg normal_mode_sync = 0;

    always @(posedge clk) begin
        if (reset) begin
            spectrum_config_meta <= 0;
            spectrum_config_sync <= 0;
            spectrum_config_seen <= 0;
            spectrum_config_ack_toggle <= 0;
            spectrum_enable_snapshot <= 0;
            passband_enable_snapshot <= 0;
            passband_left_snapshot <= 0;
            passband_right_snapshot <= 1023;
            notch_enable_snapshot <= 0;
            notch_position_snapshot <= 512;
            notch_left_snapshot <= 508;
            notch_right_snapshot <= 516;
            contour_enable_snapshot <= 0;
            contour_position_snapshot <= 512;
            contour_width_snapshot <= 64;
            width_text_pixel <= {16{8'h20}};
            width_length_pixel <= 0;
            width_text_snapshot <= {16{8'h20}};
            width_length_snapshot <= 0;
            shift_text_pixel <= {16{8'h20}};
            shift_length_pixel <= 0;
            shift_text_snapshot <= {16{8'h20}};
            shift_length_snapshot <= 0;
            notch_text_pixel <= {16{8'h20}};
            notch_text_length_pixel <= 0;
            notch_text_snapshot <= {16{8'h20}};
            notch_text_length_snapshot <= 0;
            contour_text_pixel <= {16{8'h20}};
            contour_text_length_pixel <= 0;
            contour_text_snapshot <= {16{8'h20}};
            contour_text_length_snapshot <= 0;
            spectrum_config_pending_pixel <= 0;
            spectrum_config_settle <= 0;
            normal_mode_meta <= 0;
            normal_mode_sync <= 0;
        end else begin
            spectrum_config_meta <= spectrum_config_toggle;
            spectrum_config_sync <= spectrum_config_meta;
            if (spectrum_config_sync != spectrum_config_seen) begin
                spectrum_config_seen <= spectrum_config_sync;
                spectrum_config_ack_toggle <= spectrum_config_sync;
                spectrum_enable_snapshot <= spectrum_enable;
                passband_enable_snapshot <= passband_enable;
                passband_left_snapshot <= passband_left;
                passband_right_snapshot <= passband_right;
                notch_enable_snapshot <= notch_enable;
                notch_position_snapshot <= notch_position;
                notch_left_snapshot <= notch_left;
                notch_right_snapshot <= notch_right;
                contour_enable_snapshot <= contour_enable;
                contour_position_snapshot <= contour_position;
                contour_width_snapshot <= contour_width;
                width_text_snapshot <= width_text;
                width_length_snapshot <= width_length;
                shift_text_snapshot <= shift_text;
                shift_length_snapshot <= shift_length;
                notch_text_snapshot <= notch_text;
                notch_text_length_snapshot <= notch_text_length;
                contour_text_snapshot <= contour_text;
                contour_text_length_snapshot <= contour_text_length;
                spectrum_config_pending_pixel <= 1;
                spectrum_config_settle <= 0;
            end else begin
                // Let the layout pipeline settle before applying text at vblank.
                spectrum_config_settle <= {
                    spectrum_config_settle[0], spectrum_config_pending_pixel
                };
                if (vblank && spectrum_config_pending_pixel &&
                    spectrum_config_settle[1]) begin
                    width_text_pixel <= width_text_snapshot;
                    width_length_pixel <= width_length_snapshot;
                    shift_text_pixel <= shift_text_snapshot;
                    shift_length_pixel <= shift_length_snapshot;
                    notch_text_pixel <= notch_text_snapshot;
                    notch_text_length_pixel <= notch_text_length_snapshot;
                    contour_text_pixel <= contour_text_snapshot;
                    contour_text_length_pixel <= contour_text_length_snapshot;
                    spectrum_config_pending_pixel <= 0;
                end
            end
            normal_mode_meta <= callsign_length != 0;
            normal_mode_sync <= normal_mode_meta;
        end
    end
    wire spectrum_passband_enable;
    wire [11:0] passband_x_left, passband_x_right;
    wire spectrum_notch_enable;
    wire [11:0] notch_x, notch_x_left, notch_x_right;
    wire spectrum_contour_enable;
    wire [11:0] contour_x_left, contour_x_right;

    video_layout layout (
        .clk(clk), .reset(reset), .vblank(vblank),
        .h_active(h_active), .v_active(v_active),
        .callsign_length(callsign_length),
        .frequency_length(frequency_length),
        .alert_length(alert_length),
        .spectrum_enable(spectrum_enable_snapshot),
        .normal_display_enable(normal_mode_sync),
        .passband_enable(passband_enable_snapshot),
        .passband_left(passband_left_snapshot), .passband_right(passband_right_snapshot),
        .notch_enable(notch_enable_snapshot),
        .notch_position(notch_position_snapshot),
        .notch_left(notch_left_snapshot), .notch_right(notch_right_snapshot),
        .contour_enable(contour_enable_snapshot),
        .contour_position(contour_position_snapshot), .contour_width(contour_width_snapshot),
        .font_scale_16(font_scale_16),
        .text_length(text_length), .freq_length(freq_length),
        .alert_text_length(alert_text_length),
        .logo_corner(logo_corner), .logo_left(logo_left),
        .logo_top(logo_top), .logo_size(logo_size),
        .box_enable(box_enable), .box_left(box_left),
        .box_top(box_top), .box_width(box_width),
        .text_left(text_left), .text_top(text_top),
        .glyph_height(glyph_height),
        .freq_left(freq_left), .freq_top(freq_top),
        .freq_height(freq_height),
        .alert_left(alert_left), .alert_top(alert_top),
        .spectrum_display_enable(spectrum_display_enable),
        .spectrum_left(spectrum_left), .spectrum_top(spectrum_top),
        .spectrum_height(spectrum_height), .spectrum_right(spectrum_right),
        .spectrum_scale_top(spectrum_scale_top),
        .spectrum_filter_top(spectrum_filter_top),
        .scale_x0(scale_x0), .scale_x05(scale_x05), .scale_x1(scale_x1),
        .scale_x15(scale_x15), .scale_x2(scale_x2), .scale_x25(scale_x25),
        .scale_x3(scale_x3), .scale_x35(scale_x35), .scale_x4(scale_x4),
        .grid_x0(grid_x0), .grid_x05(grid_x05), .grid_x1(grid_x1),
        .grid_x15(grid_x15), .grid_x2(grid_x2), .grid_x25(grid_x25),
        .grid_x3(grid_x3), .grid_x35(grid_x35), .grid_x4(grid_x4),
        .grid_y0(grid_y0), .grid_y1(grid_y1), .grid_y2(grid_y2),
        .grid_y3(grid_y3), .grid_y4(grid_y4),
        .width_label_x(width_label_x), .width_value_x(width_value_x),
        .shift_label_x(shift_label_x), .shift_value_x(shift_value_x),
        .notch_label_x(notch_label_x), .notch_value_x(notch_value_x),
        .contour_label_x(contour_label_x), .contour_value_x(contour_value_x),
        .separator_x0(separator_x0), .separator_x1(separator_x1),
        .separator_x2(separator_x2),
        .spectrum_passband_enable(spectrum_passband_enable),
        .passband_x_left(passband_x_left), .passband_x_right(passband_x_right),
        .spectrum_notch_enable(spectrum_notch_enable),
        .notch_x(notch_x), .notch_x_left(notch_x_left), .notch_x_right(notch_x_right),
        .spectrum_contour_enable(spectrum_contour_enable),
        .contour_x_left(contour_x_left), .contour_x_right(contour_x_right)
    );

    wire text_on_s2;
    wire [7:0] text_color_s2;
    text_renderer #(
        .UNIT_SHIFT_HI(4), .UNIT_SHIFT_LO(3), .FREQ_GLYPHS(0)
    ) callsign_text (
        .clk(clk), .reset(reset),
        .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(font_scale_16),
        .left(text_left), .top(text_top), .height(glyph_height),
        .length(text_length),
        .text(callsign), .colors(callsign_colors),
        .pixel_on(text_on_s2), .color(text_color_s2)
    );

    wire freq_on_s2;
    text_renderer #(
        .UNIT_SHIFT_HI(3), .UNIT_SHIFT_LO(2), .FREQ_GLYPHS(1)
    ) frequency_text (
        .clk(clk), .reset(reset),
        .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(font_scale_16),
        .left(freq_left), .top(freq_top), .height(freq_height),
        .length(freq_length),
        .text(frequency), .colors({16{8'hff}}),
        .pixel_on(freq_on_s2), .color()
    );

    wire alert_on_s2;
    text_renderer #(
        .UNIT_SHIFT_HI(3), .UNIT_SHIFT_LO(2), .FREQ_GLYPHS(1)
    ) alert_text (
        .clk(clk), .reset(reset),
        .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(font_scale_16),
        .left(alert_left), .top(alert_top), .height(freq_height),
        .length(alert_text_length),
        .text(alert), .colors({16{8'hff}}),
        .pixel_on(alert_on_s2), .color()
    );

    wire filter_name_on_s2;
    wire filter_value_on_s2;
    wire shift_name_on_s2, shift_value_on_s2;
    wire notch_name_on_s2, notch_value_on_s2;
    wire contour_name_on_s2, contour_value_on_s2;
    localparam [2:0] SPECTRUM_TEXT_HI = 2;
    localparam [2:0] SPECTRUM_TEXT_LO = 1;

    text_renderer #(.UNIT_SHIFT_HI(SPECTRUM_TEXT_HI), .UNIT_SHIFT_LO(SPECTRUM_TEXT_LO), .FREQ_GLYPHS(1)) width_name (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(width_label_x), .top(spectrum_filter_top), .height(12'd14),
        .length(5'd5), .text(128'h57494454480000000000000000000000),
        .colors({16{8'hff}}), .pixel_on(filter_name_on_s2), .color()
    );
    text_renderer #(.UNIT_SHIFT_HI(SPECTRUM_TEXT_HI), .UNIT_SHIFT_LO(SPECTRUM_TEXT_LO), .FREQ_GLYPHS(1)) width_value (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(width_value_x), .top(spectrum_filter_top), .height(12'd14),
        .length(width_length_pixel), .text(width_text_pixel),
        .colors({16{8'hff}}), .pixel_on(filter_value_on_s2), .color()
    );
    text_renderer #(.UNIT_SHIFT_HI(SPECTRUM_TEXT_HI), .UNIT_SHIFT_LO(SPECTRUM_TEXT_LO), .FREQ_GLYPHS(1)) shift_name (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(shift_label_x), .top(spectrum_filter_top), .height(12'd14),
        .length(5'd5), .text(128'h53484946540000000000000000000000),
        .colors({16{8'hff}}), .pixel_on(shift_name_on_s2), .color()
    );
    text_renderer #(.UNIT_SHIFT_HI(SPECTRUM_TEXT_HI), .UNIT_SHIFT_LO(SPECTRUM_TEXT_LO), .FREQ_GLYPHS(1)) shift_value (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(shift_value_x), .top(spectrum_filter_top), .height(12'd14),
        .length(shift_length_pixel), .text(shift_text_pixel),
        .colors({16{8'hff}}), .pixel_on(shift_value_on_s2), .color()
    );
    text_renderer #(.UNIT_SHIFT_HI(SPECTRUM_TEXT_HI), .UNIT_SHIFT_LO(SPECTRUM_TEXT_LO), .FREQ_GLYPHS(1)) notch_name (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(notch_label_x), .top(spectrum_filter_top), .height(12'd14),
        .length(5'd5), .text(128'h4E4F5443480000000000000000000000),
        .colors({16{8'hff}}), .pixel_on(notch_name_on_s2), .color()
    );
    text_renderer #(.UNIT_SHIFT_HI(SPECTRUM_TEXT_HI), .UNIT_SHIFT_LO(SPECTRUM_TEXT_LO), .FREQ_GLYPHS(1)) notch_value (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(notch_value_x), .top(spectrum_filter_top), .height(12'd14),
        .length(notch_text_length_pixel), .text(notch_text_pixel),
        .colors({16{8'hff}}), .pixel_on(notch_value_on_s2), .color()
    );
    text_renderer #(.UNIT_SHIFT_HI(SPECTRUM_TEXT_HI), .UNIT_SHIFT_LO(SPECTRUM_TEXT_LO), .FREQ_GLYPHS(1)) contour_name (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(contour_label_x), .top(spectrum_filter_top), .height(12'd14),
        .length(5'd7), .text(128'h434F4E544F5552000000000000000000),
        .colors({16{8'hff}}), .pixel_on(contour_name_on_s2), .color()
    );
    text_renderer #(.UNIT_SHIFT_HI(SPECTRUM_TEXT_HI), .UNIT_SHIFT_LO(SPECTRUM_TEXT_LO), .FREQ_GLYPHS(1)) contour_value (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(contour_value_x), .top(spectrum_filter_top), .height(12'd14),
        .length(contour_text_length_pixel), .text(contour_text_pixel),
        .colors({16{8'hff}}), .pixel_on(contour_value_on_s2), .color()
    );
    wire filter_text_on_s2 =
        filter_name_on_s2 | filter_value_on_s2 | shift_name_on_s2 |
        shift_value_on_s2 | notch_name_on_s2 | notch_value_on_s2 |
        contour_name_on_s2 | contour_value_on_s2;

    wire scale_text0_on_s2, scale_text1_on_s2, scale_text2_on_s2;
    wire scale_text3_on_s2, scale_text4_on_s2;
    text_renderer #(.UNIT_SHIFT_HI(SPECTRUM_TEXT_HI), .UNIT_SHIFT_LO(SPECTRUM_TEXT_LO), .FREQ_GLYPHS(1)) scale_text0 (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(scale_x0), .top(spectrum_scale_top), .height(12'd14),
        .length(5'd15), .text(128'h302020202020202020202020302E3520),
        .colors({16{8'hff}}), .pixel_on(scale_text0_on_s2), .color()
    );
    text_renderer #(.UNIT_SHIFT_HI(SPECTRUM_TEXT_HI), .UNIT_SHIFT_LO(SPECTRUM_TEXT_LO), .FREQ_GLYPHS(1)) scale_text1 (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(scale_x1), .top(spectrum_scale_top), .height(12'd14),
        .length(5'd15), .text(128'h312020202020202020202020312E3520),
        .colors({16{8'hff}}), .pixel_on(scale_text1_on_s2), .color()
    );
    text_renderer #(.UNIT_SHIFT_HI(SPECTRUM_TEXT_HI), .UNIT_SHIFT_LO(SPECTRUM_TEXT_LO), .FREQ_GLYPHS(1)) scale_text2 (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(scale_x2), .top(spectrum_scale_top), .height(12'd14),
        .length(5'd15), .text(128'h322020202020202020202020322E3520),
        .colors({16{8'hff}}), .pixel_on(scale_text2_on_s2), .color()
    );
    text_renderer #(.UNIT_SHIFT_HI(SPECTRUM_TEXT_HI), .UNIT_SHIFT_LO(SPECTRUM_TEXT_LO), .FREQ_GLYPHS(1)) scale_text3 (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(scale_x3), .top(spectrum_scale_top), .height(12'd14),
        .length(5'd15), .text(128'h332020202020202020202020332E3520),
        .colors({16{8'hff}}), .pixel_on(scale_text3_on_s2), .color()
    );
    text_renderer #(.UNIT_SHIFT_HI(SPECTRUM_TEXT_HI), .UNIT_SHIFT_LO(SPECTRUM_TEXT_LO), .FREQ_GLYPHS(1)) scale_text4 (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(scale_x4), .top(spectrum_scale_top), .height(12'd14),
        .length(5'd1), .text(128'h34202020202020202020202020202020),
        .colors({16{8'hff}}), .pixel_on(scale_text4_on_s2), .color()
    );
    wire scale_text_on_s2 = scale_text0_on_s2 | scale_text1_on_s2 |
        scale_text2_on_s2 | scale_text3_on_s2 | scale_text4_on_s2;

    wire filter_value_any_s2 = filter_value_on_s2 | shift_value_on_s2 |
        notch_value_on_s2 | contour_value_on_s2;
    reg filter_text_on_s3 = 0;
    reg scale_text_on_s3 = 0;
    reg [23:0] filter_text_rgb_s3 = 0;
    reg [23:0] scale_text_rgb_s3 = 0;
    always @(posedge clk) begin
        if (reset) begin
            filter_text_on_s3 <= 0;
            scale_text_on_s3 <= 0;
            filter_text_rgb_s3 <= 0;
            scale_text_rgb_s3 <= 0;
        end else begin
            filter_text_on_s3 <= filter_text_on_s2;
            scale_text_on_s3 <= scale_text_on_s2;
            filter_text_rgb_s3 <= filter_value_any_s2
                ? 24'hE4EEF8 : 24'h7FAFC8;
            scale_text_rgb_s3 <= 24'h7FAFC8;
        end
    end

    reg separator_s1 = 0;
    reg separator_s2 = 0;
    reg separator_s3 = 0;
    always @(posedge clk) begin
        if (reset) begin
            separator_s1 <= 0;
            separator_s2 <= 0;
            separator_s3 <= 0;
        end else begin
            separator_s1 <= spectrum_display_enable &&
                y >= spectrum_filter_top && y < spectrum_filter_top + 12'd14 &&
                (x_next == separator_x0 || x_next == separator_x1 ||
                 x_next == separator_x2);
            separator_s2 <= separator_s1;
            separator_s3 <= separator_s2;
        end
    end

    reg alert_phase_meta = 1'b1;
    reg alert_phase_sync = 1'b1;
    reg alert_phase_frame = 1'b1;
    always @(posedge clk) begin
        if (reset) begin
            alert_phase_meta <= 1'b1;
            alert_phase_sync <= 1'b1;
            alert_phase_frame <= 1'b1;
        end else begin
            alert_phase_meta <= alert_phase;
            alert_phase_sync <= alert_phase_meta;
            if (vblank)
                alert_phase_frame <= alert_phase_sync;
        end
    end

    wire border_s1, fill_s1;
    box_renderer box (
        .clk(clk), .reset(reset),
        .x_next(x_next), .line_start(line_start), .y(y),
        .enable(box_enable),
        .left(box_left), .top(box_top), .width(box_width),
        .border(border_s1), .fill(fill_s1)
    );

    wire logo_on_s10;
    wire [23:0] logo_rgb_s10;
    logo_renderer logo (
        .clk(clk), .reset(reset),
        .x_next(x_next), .line_start(line_start), .line_end(line_end),
        .y(y), .y_next(y_next), .v_active(v_active),
        .logo_corner(logo_corner), .logo_left(logo_left),
        .logo_top(logo_top), .logo_size(logo_size),
        .logo_on(logo_on_s10), .logo_rgb(logo_rgb_s10)
    );

    reg packet_ready_sync0 = 0;
    reg packet_ready_sync1 = 0;
    reg packet_ready_seen = 0;
    reg fresh_sync0 = 0;
    reg fresh_sync1 = 0;
    always @(posedge clk) begin
        if (reset) begin
            packet_ready_sync0 <= 0;
            packet_ready_sync1 <= 0;
            packet_ready_seen <= 0;
            packet_ack_toggle <= 0;
            spectrum_read_bank <= 0;
            fresh_sync0 <= 0;
            fresh_sync1 <= 0;
        end else begin
            packet_ready_sync0 <= packet_ready_toggle;
            packet_ready_sync1 <= packet_ready_sync0;
            fresh_sync0 <= spectrum_fresh_frame;
            fresh_sync1 <= fresh_sync0;
            if (vblank && packet_ready_sync1 != packet_ready_seen) begin
                packet_ready_seen <= packet_ready_sync1;
                spectrum_read_bank <= !spectrum_read_bank;
                packet_ack_toggle <= packet_ready_sync1;
            end
        end
    end

    wire spectrum_on_s2;
    wire [23:0] spectrum_rgb_s2;
    spectrum_renderer spectrum (
        .clk(clk), .reset(reset),
        .x_next(x_next), .y(y),
        .spectrum_left(spectrum_left), .spectrum_top(spectrum_top),
        .spectrum_height(spectrum_height), .spectrum_right(spectrum_right),
        .grid_x0(grid_x0), .grid_x05(grid_x05), .grid_x1(grid_x1),
        .grid_x15(grid_x15), .grid_x2(grid_x2), .grid_x25(grid_x25),
        .grid_x3(grid_x3), .grid_x35(grid_x35), .grid_x4(grid_x4),
        .grid_y0(grid_y0), .grid_y1(grid_y1), .grid_y2(grid_y2),
        .grid_y3(grid_y3), .grid_y4(grid_y4),
        .spectrum_enable(spectrum_display_enable),
        .spectrum_passband_enable(spectrum_passband_enable),
        .passband_x_left(passband_x_left), .passband_x_right(passband_x_right),
        .spectrum_notch_enable(spectrum_notch_enable),
        .notch_x(notch_x), .notch_x_left(notch_x_left), .notch_x_right(notch_x_right),
        .spectrum_contour_enable(spectrum_contour_enable),
        .contour_x_left(contour_x_left), .contour_x_right(contour_x_right),
        .amplitude(spectrum_amplitude),
        .fresh_frame(fresh_sync1),
        .read_addr(spectrum_read_addr),
        .pixel_on(spectrum_on_s2), .rgb(spectrum_rgb_s2)
    );

    wire spectrum_section_on_s3 = spectrum_display_enable &&
        (spectrum_on_s2 | filter_text_on_s3 | scale_text_on_s3 | separator_s3);
    wire [23:0] spectrum_section_rgb_s3 =
        spectrum_on_s2 ? spectrum_rgb_s2 :
        filter_text_on_s3 ? filter_text_rgb_s3 :
        scale_text_on_s3 ? scale_text_rgb_s3 :
        separator_s3 ? 24'h24404F : 24'h000000;

    // Delay lines aligning every branch at stage N-1, ahead of the
    // registered output stage N.
    reg [N-1:1] hsync_d = {(N-1){1'b1}};
    reg [N-1:1] vsync_d = {(N-1){1'b1}};
    reg [N-1:1] active_d = 0;
    reg [N-1:3] text_d = 0;
    reg [N-1:3] freq_d = 0;
    reg [N-1:3] alert_d = 0;
    reg [N-1:2] border_d = 0;
    reg [N-1:2] fill_d = 0;
    reg [N-1:3] spectrum_section_d = 0;
    reg [7:0] text_color_d [3:N-1];
    reg [23:0] freq_color_d [1:N-1];
    reg [23:0] alert_color_d [1:N-1];
    reg [23:0] spectrum_section_rgb_d [3:N-1];
    integer i;

    initial begin
        for (i = 3; i <= N - 1; i = i + 1)
            text_color_d[i] = 0;
        for (i = 1; i <= N - 1; i = i + 1) begin
            freq_color_d[i] = 0;
            alert_color_d[i] = 0;
        end
        for (i = 3; i <= N - 1; i = i + 1)
            spectrum_section_rgb_d[i] = 0;
    end

    // The logo branch leaves its renderer at a fixed stage; pad it out when
    // the configured pipeline is deeper than the renderer.
    wire logo_on_final;
    wire [23:0] logo_rgb_final;
    generate
        if (N > LOGO_STAGES) begin : logo_pad
            reg [N-LOGO_STAGES:1] on_d = 0;
            reg [23:0] rgb_d [1:N-LOGO_STAGES];
            integer j;
            always @(posedge clk) begin
                if (reset) begin
                    on_d <= 0;
                    for (j = 1; j <= N - LOGO_STAGES; j = j + 1)
                        rgb_d[j] <= 0;
                end else begin
                    // Width truncation keeps the lower bits: shift-in at LSB.
                    on_d <= {on_d, logo_on_s10};
                    rgb_d[1] <= logo_rgb_s10;
                    for (j = 2; j <= N - LOGO_STAGES; j = j + 1)
                        rgb_d[j] <= rgb_d[j-1];
                end
            end
            assign logo_on_final = on_d[N-LOGO_STAGES];
            assign logo_rgb_final = rgb_d[N-LOGO_STAGES];
        end else begin : logo_direct
            assign logo_on_final = logo_on_s10;
            assign logo_rgb_final = logo_rgb_s10;
        end
    endgenerate

    always @(posedge clk) begin
        if (reset) begin
            hsync <= 1;
            vsync <= 1;
            active <= 0;
            rgb <= 0;
            hsync_d <= {(N-1){1'b1}};
            vsync_d <= {(N-1){1'b1}};
            active_d <= 0;
            text_d <= 0;
            freq_d <= 0;
            alert_d <= 0;
            border_d <= 0;
            fill_d <= 0;
            spectrum_section_d <= 0;
            for (i = 3; i <= N - 1; i = i + 1)
                text_color_d[i] <= 0;
            for (i = 1; i <= N - 1; i = i + 1) begin
                freq_color_d[i] <= 0;
                alert_color_d[i] <= 0;
            end
            for (i = 3; i <= N - 1; i = i + 1)
                spectrum_section_rgb_d[i] <= 0;
        end else begin
            hsync_d <= {hsync_d[N-2:1], hsync_now};
            vsync_d <= {vsync_d[N-2:1], vsync_now};
            active_d <= {active_d[N-2:1], active_now};
            text_d <= {text_d[N-2:3], text_on_s2};
            freq_d <= {freq_d[N-2:3], freq_on_s2};
            alert_d <= {alert_d[N-2:3], alert_on_s2 && alert_phase_frame};
            border_d <= {border_d[N-2:2], border_s1};
            fill_d <= {fill_d[N-2:2], fill_s1};
            spectrum_section_d <= {spectrum_section_d[N-2:3], spectrum_section_on_s3};
            spectrum_section_rgb_d[3] <= spectrum_section_rgb_s3;
            for (i = 4; i <= N - 1; i = i + 1)
                spectrum_section_rgb_d[i] <= spectrum_section_rgb_d[i-1];
            text_color_d[3] <= text_color_s2;
            for (i = 4; i <= N - 1; i = i + 1)
                text_color_d[i] <= text_color_d[i-1];
            freq_color_d[1] <= frequency_color;
            alert_color_d[1] <= alert_color;
            for (i = 2; i <= N - 1; i = i + 1) begin
                freq_color_d[i] <= freq_color_d[i-1];
                alert_color_d[i] <= alert_color_d[i-1];
            end
            hsync <= hsync_d[N-1];
            vsync <= vsync_d[N-1];
            active <= active_d[N-1];
            rgb <= text_d[N-1] ? expand332(text_color_d[N-1]) :
                   freq_d[N-1] ? freq_color_d[N-1] :
                   alert_d[N-1] ? alert_color_d[N-1] :
                   border_d[N-1] ? 24'h909090 :
                   fill_d[N-1] ? 24'h202020 :
                   spectrum_section_d[N-1] ? spectrum_section_rgb_d[N-1] :
                   logo_on_final ? logo_rgb_final : 24'h000000;
        end
    end

    function [23:0] expand332;
        input [7:0] c;
        begin
            expand332 = {c[7:5], c[7:5], c[7:6],
                         c[4:2], c[4:2], c[4:3],
                         {4{c[1:0]}}};
        end
    endfunction
endmodule

`default_nettype wire
