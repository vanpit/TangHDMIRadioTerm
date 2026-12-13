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
    parameter PIPELINE_DELAY = 11,
    parameter SDRAM_STATUS_ENABLE = 0,
    parameter WATERFALL_ENABLE = 0,
    parameter WATERFALL_CENTER_LINE_WIDTH = 3,
    parameter WATERFALL_EDGE_LINE_WIDTH = 2
)(
    input wire clk,
    input wire reset,
    input wire sdram_testing, sdram_passed, sdram_failed,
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
    input wire status_panel_config_toggle,
    output reg status_panel_config_ack_toggle = 0,
    input wire status_panel_visible,
    input wire [4:0] status_panel_count,
    output reg status_panel_read_bank = 0,
    output wire [3:0] status_order_address,
    input wire [3:0] status_order_data,
    output wire [3:0] status_descriptor_address,
    input wire [87:0] status_descriptor,
    output wire [7:0] status_text_address,
    input wire [7:0] status_text_data,
    input wire main_config_toggle,
    output reg main_config_ack_toggle = 0,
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
    input wire waterfall_config_toggle, input wire waterfall_memory_ack,
    output wire waterfall_config_ack,
    input wire waterfall_mode, input wire [3:0] waterfall_flags,
    input wire [7:0] waterfall_shade,
    input wire [31:0] waterfall_center, waterfall_left, waterfall_right,
    input wire [127:0] waterfall_label0, waterfall_label1, waterfall_label2,
    input wire [4:0] waterfall_length0, waterfall_length1, waterfall_length2,
    input wire waterfall_memory_online,
    input wire waterfall_read_ack, input wire waterfall_read_has_data,
    output wire waterfall_frame_toggle, output wire waterfall_read_toggle,
    output wire [6:0] waterfall_read_row, output wire waterfall_read_bank,
    output wire waterfall_display_bank, output wire [10:0] waterfall_read_address,
    input wire [7:0] waterfall_intensity,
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
    wire [11:0] status_left, status_top;
    reg [2:0] sdram_meta = 0, sdram_sync = 0;
    reg [1:0] sdram_frame = 0;
    always @(posedge clk) begin
        if (reset) begin
            sdram_meta <= 0;
            sdram_sync <= 0;
            sdram_frame <= 0;
        end else begin
            sdram_meta <= {sdram_failed, sdram_passed, sdram_testing};
            sdram_sync <= sdram_meta;
            if (vblank) begin
                if (sdram_sync[2]) sdram_frame <= 3;
                else if (sdram_sync[1]) sdram_frame <= 2;
                else if (sdram_sync[0]) sdram_frame <= 1;
                else sdram_frame <= 0;
            end
        end
    end
    wire spectrum_display_enable;
    wire [11:0] spectrum_left, spectrum_top, spectrum_height, spectrum_right;
    wire [11:0] spectrum_scale_top, spectrum_filter_top;
    wire [11:0] scale_x0, scale_x05, scale_x1, scale_x15, scale_x2;
    wire [11:0] scale_x25, scale_x3, scale_x35, scale_x4;
    wire [11:0] rf_scale_x0, rf_scale_x1, rf_scale_x2;
    wire [11:0] grid_x0, grid_x05, grid_x1, grid_x15, grid_x2;
    wire [11:0] grid_x25, grid_x3, grid_x35, grid_x4;
    wire [11:0] grid_y0, grid_y1, grid_y2, grid_y3, grid_y4;
    wire [11:0] width_label_x, width_value_x, shift_label_x, shift_value_x;
    wire [11:0] notch_label_x, notch_value_x, contour_label_x, contour_value_x;
    wire [11:0] separator_x0, separator_x1, separator_x2;
    reg main_config_meta = 0;
    reg main_config_sync = 0;
    reg main_config_seen = 0;
    reg main_config_pending_pixel = 0;
    reg main_config_valid = 0;
    reg [1:0] main_config_age = 0;
    reg main_config_capture_ready = 0;
    reg [127:0] callsign_pixel = {16{8'h20}};
    reg [4:0] callsign_length_pixel = 0;
    reg [127:0] callsign_colors_pixel = {16{8'hff}};
    reg [127:0] frequency_pixel = {16{8'h20}};
    reg [4:0] frequency_length_pixel = 0;
    reg [23:0] frequency_color_pixel = 24'h4080ff;
    reg [127:0] alert_pixel = {16{8'h20}};
    reg [4:0] alert_length_pixel = 0;
    reg [23:0] alert_color_pixel = 24'hff0000;
    reg status_panel_meta = 0;
    reg status_panel_sync = 0;
    reg status_panel_seen = 0;
    reg status_panel_pending = 0;
    reg status_panel_visible_pixel = 0;
    reg [4:0] status_panel_count_pixel = 0;
    reg main_text_copy_pending = 0;
    reg main_text_copy_active = 0;
    reg [3:0] main_text_copy_index = 0;
    wire [3:0] callsign_text_address;
    wire [3:0] frequency_text_address;
    wire [3:0] alert_text_address;
    wire [7:0] callsign_text_char;
    wire [7:0] callsign_text_color;
    wire [7:0] frequency_text_char;
    wire [7:0] alert_text_char;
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
    reg [4:0] width_length_pixel = 0;
    reg [4:0] width_length_snapshot = 0;
    reg [4:0] shift_length_pixel = 0;
    reg [4:0] shift_length_snapshot = 0;
    reg [4:0] notch_text_length_pixel = 0;
    reg [4:0] notch_text_length_snapshot = 0;
    reg [4:0] contour_text_length_pixel = 0;
    reg [4:0] contour_text_length_snapshot = 0;
    reg spectrum_config_pending_pixel = 0;
    reg normal_mode_meta = 0;
    reg normal_mode_sync = 0;
    reg spectrum_text_copy_active = 0;
    reg [5:0] spectrum_text_copy_index = 0;
    wire [5:0] spectrum_text_address;
    wire [7:0] spectrum_text_char;
    wire [7:0] spectrum_text_copy_data;
    wire spectrum_config_arrival =
        spectrum_config_sync != spectrum_config_seen;
    wire spectrum_text_copy_room = vblank &&
        ((y < v_total - 1'b1) ||
         (h_total > 12'd65 && x <= h_total - 12'd65));
    wire spectrum_text_copy_start = !spectrum_text_copy_active &&
        spectrum_config_pending_pixel && spectrum_text_copy_room;
    wire spectrum_config_commit = spectrum_text_copy_active &&
        spectrum_text_copy_index == 6'd63 && vblank &&
        !spectrum_config_arrival;

    reg [7:0] spectrum_text_copy_byte;
    always @* begin
        case (spectrum_text_copy_index[5:4])
            2'd0: spectrum_text_copy_byte =
                width_text[127 - (spectrum_text_copy_index[3:0] * 8) -: 8];
            2'd1: spectrum_text_copy_byte =
                shift_text[127 - (spectrum_text_copy_index[3:0] * 8) -: 8];
            2'd2: spectrum_text_copy_byte =
                notch_text[127 - (spectrum_text_copy_index[3:0] * 8) -: 8];
            default: spectrum_text_copy_byte =
                contour_text[127 - (spectrum_text_copy_index[3:0] * 8) -: 8];
        endcase
    end
    assign spectrum_text_copy_data = spectrum_text_copy_byte;

    spectrum_text_memory spectrum_text_store (
        .clk(clk),
        .write_enable(!reset && spectrum_text_copy_active),
        .write_address(spectrum_text_copy_index),
        .write_data(spectrum_text_copy_data),
        .read_address(spectrum_text_address),
        .read_data(spectrum_text_char)
    );

    always @(posedge clk) begin
        if (reset) begin
            spectrum_text_copy_active <= 0;
            spectrum_text_copy_index <= 0;
        end else if (spectrum_config_commit) begin
            spectrum_text_copy_active <= 0;
            spectrum_text_copy_index <= 0;
        end else if (spectrum_text_copy_start) begin
            spectrum_text_copy_active <= 1;
            spectrum_text_copy_index <= 0;
        end else if (spectrum_text_copy_active) begin
            spectrum_text_copy_index <= spectrum_text_copy_index + 1'b1;
        end
    end

    wire [7:0] callsign_copy_char =
        callsign_pixel[127 - (main_text_copy_index * 8) -: 8];
    wire [7:0] callsign_copy_color =
        callsign_colors_pixel[127 - (main_text_copy_index * 8) -: 8];
    wire [7:0] frequency_copy_char =
        frequency_pixel[127 - (main_text_copy_index * 8) -: 8];
    wire [7:0] alert_copy_char =
        alert_pixel[127 - (main_text_copy_index * 8) -: 8];

    main_text_memory main_text_store (
        .clk(clk),
        .callsign_write_enable(main_text_copy_active),
        .frequency_write_enable(main_text_copy_active),
        .alert_write_enable(main_text_copy_active),
        .write_address(main_text_copy_index),
        .callsign_write_data(callsign_copy_char),
        .callsign_color_write_data(callsign_copy_color),
        .frequency_write_data(frequency_copy_char),
        .alert_write_data(alert_copy_char),
        .callsign_read_address(callsign_text_address),
        .frequency_read_address(frequency_text_address),
        .alert_read_address(alert_text_address),
        .callsign_read_data(callsign_text_char),
        .callsign_color_read_data(callsign_text_color),
        .frequency_read_data(frequency_text_char),
        .alert_read_data(alert_text_char)
    );

    always @(posedge clk) begin
        if (reset) begin
            main_config_meta <= 0;
            main_config_sync <= 0;
            main_config_seen <= 0;
            main_config_ack_toggle <= 0;
            main_config_pending_pixel <= 0;
            main_config_valid <= 0;
            main_config_age <= 0;
            main_config_capture_ready <= 0;
            main_text_copy_pending <= 0;
            main_text_copy_active <= 0;
            main_text_copy_index <= 0;
            callsign_pixel <= {16{8'h20}};
            callsign_length_pixel <= 0;
            callsign_colors_pixel <= {16{8'hff}};
            frequency_pixel <= {16{8'h20}};
            frequency_length_pixel <= 0;
            frequency_color_pixel <= 24'h4080ff;
            alert_pixel <= {16{8'h20}};
            alert_length_pixel <= 0;
            alert_color_pixel <= 24'hff0000;
        end else begin
            main_config_meta <= main_config_toggle;
            main_config_sync <= main_config_meta;
            main_config_capture_ready <= main_config_pending_pixel &&
                main_config_age == 2'd2 && main_config_sync == main_config_seen &&
                !main_text_copy_pending &&
                !main_text_copy_active && vblank && h_total > 12'd19 &&
                ((y < v_total - 1'b1) ||
                 x <= h_total - 12'd19);
            if (main_config_sync != main_config_seen) begin
                main_config_seen <= main_config_sync;
                main_config_pending_pixel <= 1;
                main_config_age <= 0;
            end else if (main_config_pending_pixel) begin
                if (main_config_age != 2'd2)
                    main_config_age <= main_config_age + 1'b1;
                if (main_config_capture_ready) begin
                    callsign_pixel <= callsign;
                    callsign_length_pixel <= callsign_length;
                    callsign_colors_pixel <= callsign_colors;
                    frequency_pixel <= frequency;
                    frequency_length_pixel <= frequency_length;
                    frequency_color_pixel <= frequency_color;
                    alert_pixel <= alert;
                    alert_length_pixel <= alert_length;
                    alert_color_pixel <= alert_color;
                    main_config_valid <= 1;
                    main_config_pending_pixel <= 0;
                    main_config_age <= 0;
                    main_text_copy_pending <= 1;
                end
            end
            if (main_text_copy_pending && vblank &&
                !main_text_copy_active) begin
                main_text_copy_active <= 1;
                main_text_copy_index <= 0;
                main_text_copy_pending <= 0;
            end else if (main_text_copy_active) begin
                if (main_text_copy_index == 4'd15) begin
                    main_text_copy_active <= 0;
                    if (!main_config_pending_pixel)
                        main_config_ack_toggle <= main_config_seen;
                end else begin
                    main_text_copy_index <= main_text_copy_index + 1'b1;
                end
            end
        end
    end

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
            width_length_pixel <= 0;
            width_length_snapshot <= 0;
            shift_length_pixel <= 0;
            shift_length_snapshot <= 0;
            notch_text_length_pixel <= 0;
            notch_text_length_snapshot <= 0;
            contour_text_length_pixel <= 0;
            contour_text_length_snapshot <= 0;
            spectrum_config_pending_pixel <= 0;
            normal_mode_meta <= 0;
            normal_mode_sync <= 0;
        end else begin
            spectrum_config_meta <= spectrum_config_toggle;
            spectrum_config_sync <= spectrum_config_meta;
            if (spectrum_config_sync != spectrum_config_seen) begin
                spectrum_config_seen <= spectrum_config_sync;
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
                width_length_snapshot <= width_length;
                shift_length_snapshot <= shift_length;
                notch_text_length_snapshot <= notch_text_length;
                contour_text_length_snapshot <= contour_text_length;
                spectrum_config_pending_pixel <= 1;
            end else begin
                if (spectrum_config_commit) begin
                    width_length_pixel <= width_length_snapshot;
                    shift_length_pixel <= shift_length_snapshot;
                    notch_text_length_pixel <= notch_text_length_snapshot;
                    contour_text_length_pixel <= contour_text_length_snapshot;
                    spectrum_config_ack_toggle <= spectrum_config_sync;
                    spectrum_config_pending_pixel <= 0;
                end
            end
            normal_mode_meta <= callsign_length_pixel != 0;
            normal_mode_sync <= normal_mode_meta;
        end
    end
    wire spectrum_passband_enable;
    wire [11:0] passband_x_left, passband_x_right;
    wire spectrum_notch_enable;
    wire [11:0] notch_x, notch_x_left, notch_x_right;
    wire spectrum_contour_enable;
    wire [11:0] contour_x_left, contour_x_right;
    wire [11:0] status_panel_clip_left, status_panel_clip_top;
    wire [11:0] status_panel_clip_right, status_panel_clip_bottom;

    always @(posedge clk) begin
        if (reset) begin
            status_panel_meta <= 0;
            status_panel_sync <= 0;
            status_panel_seen <= 0;
            status_panel_pending <= 0;
            status_panel_visible_pixel <= 0;
            status_panel_count_pixel <= 0;
            status_panel_read_bank <= 0;
            status_panel_config_ack_toggle <= 0;
        end else begin
            status_panel_meta <= status_panel_config_toggle;
            status_panel_sync <= status_panel_meta;
            if (status_panel_sync != status_panel_seen) begin
                status_panel_seen <= status_panel_sync;
                status_panel_pending <= 1;
            end
            if (status_panel_pending && vblank &&
                (y != v_total - 1'b1 || x < h_active)) begin
                status_panel_visible_pixel <= status_panel_visible;
                status_panel_count_pixel <= status_panel_count;
                status_panel_read_bank <= status_panel_seen;
                status_panel_pending <= 0;
                status_panel_config_ack_toggle <= status_panel_seen;
            end
        end
    end

    video_layout layout (
        .clk(clk), .reset(reset), .vblank(vblank),
        .spectrum_commit(spectrum_config_commit),
        .h_active(h_active), .v_active(v_active),
        .callsign_length(callsign_length_pixel),
        .frequency_length(frequency_length_pixel),
        .alert_length(alert_length_pixel),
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
        .status_left(status_left), .status_top(status_top),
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
        .contour_x_left(contour_x_left), .contour_x_right(contour_x_right),
        .status_panel_clip_left(status_panel_clip_left),
        .status_panel_clip_top(status_panel_clip_top),
        .status_panel_clip_right(status_panel_clip_right),
        .status_panel_clip_bottom(status_panel_clip_bottom)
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
        .text_char(callsign_text_char),
        .text_color(callsign_text_color),
        .text_address(callsign_text_address),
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
        .text_char(frequency_text_char),
        .text_color(8'hff),
        .text_address(frequency_text_address),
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
        .text_char(alert_text_char),
        .text_color(8'hff),
        .text_address(alert_text_address),
        .pixel_on(alert_on_s2), .color()
    );

    wire waterfall_mode_pixel;
    wire [7:0] rf_text_char;
    wire [5:0] rf_text_address;
    wire [4:0] rf_length0, rf_length1, rf_length2;
    wire waterfall_on_s2;
    wire [23:0] waterfall_rgb_s2;
    wire panel_enable = waterfall_mode_pixel ? normal_mode_sync : spectrum_display_enable;
    generate if (WATERFALL_ENABLE) begin : waterfall
        reg config_meta = 0, config_sync = 0;
        reg memory_ack_meta = 0, memory_ack_sync = 0;
        reg config_ack = 0, mode_pixel = 0, mode_pending = 0;
        reg [3:0] flags = 0;
        reg [7:0] shade = 0;
        reg [31:0] center = 0, left = 0, right = 0;
        reg [4:0] length0 = 0, length1 = 0, length2 = 0;
        reg copy_active = 0;
        reg [5:0] copy_index = 0;
        reg [7:0] copy_byte;
        wire center_visible, left_visible, right_visible, shade_visible;
        wire [WATERFALL_CENTER_LINE_WIDTH*12-1:0] center_pixels;
        wire [WATERFALL_EDGE_LINE_WIDTH*12-1:0] left_pixels, right_pixels;
        wire [11:0] left_x, right_x;
        wire display_bank, display_valid;
        assign left_x = left_pixels[(WATERFALL_EDGE_LINE_WIDTH / 2)*12 +: 12];
        assign right_x = right_pixels[(WATERFALL_EDGE_LINE_WIDTH / 2)*12 +: 12];

        always @* begin
            case (copy_index[5:4])
                0: copy_byte = waterfall_label0[127 - copy_index[3:0] * 8 -: 8];
                1: copy_byte = waterfall_label1[127 - copy_index[3:0] * 8 -: 8];
                default: copy_byte = waterfall_label2[127 - copy_index[3:0] * 8 -: 8];
            endcase
        end
        spectrum_text_memory rf_text_store (
            .clk(clk), .write_enable(copy_active), .write_address(copy_index),
            .write_data(copy_byte), .read_address(rf_text_address),
            .read_data(rf_text_char)
        );
        always @(posedge clk) begin
            if (reset) begin
                config_meta <= 0; config_sync <= 0;
                memory_ack_meta <= 0; memory_ack_sync <= 0;
                config_ack <= 0; mode_pixel <= 0; mode_pending <= 0;
                flags <= 0; shade <= 0;
                center <= 0; left <= 0; right <= 0;
                length0 <= 0; length1 <= 0; length2 <= 0;
                copy_active <= 0; copy_index <= 0;
            end else begin
                config_meta <= waterfall_config_toggle;
                config_sync <= config_meta;
                memory_ack_meta <= waterfall_memory_ack;
                memory_ack_sync <= memory_ack_meta;
                if (!copy_active && config_sync != config_ack &&
                    memory_ack_sync == config_sync && waterfall_memory_online &&
                    vblank && y < v_total - 1'b1) begin
                    mode_pending <= waterfall_mode;
                    flags <= waterfall_flags; shade <= waterfall_shade;
                    center <= waterfall_center; left <= waterfall_left; right <= waterfall_right;
                    length0 <= waterfall_length0; length1 <= waterfall_length1;
                    length2 <= waterfall_length2;
                    copy_active <= 1;
                    copy_index <= 0;
                end else if (copy_active) begin
                    if (copy_index == 47) begin
                        copy_active <= 0;
                        mode_pixel <= mode_pending;
                        config_ack <= config_sync;
                    end else copy_index <= copy_index + 1'b1;
                end
            end
        end
        waterfall_overlay_layout #(
            .CENTER_LINE_WIDTH(WATERFALL_CENTER_LINE_WIDTH),
            .EDGE_LINE_WIDTH(WATERFALL_EDGE_LINE_WIDTH)
        ) overlay_layout (
            .clk(clk), .reset(reset), .vblank(vblank), .flags(flags),
            .center(center), .left(left), .right(right), .graph_left(spectrum_left),
            .graph_right(spectrum_right),
            .center_visible(center_visible), .left_visible(left_visible),
            .right_visible(right_visible), .shade_visible(shade_visible),
            .center_pixels(center_pixels), .left_pixels(left_pixels),
            .right_pixels(right_pixels)
        );
        waterfall_scale_layout scale_layout (
            .clk(clk), .reset(reset), .vblank(vblank),
            .graph_left(spectrum_left), .graph_right(spectrum_right),
            .middle_length(length1), .right_length(length2),
            .x0(rf_scale_x0), .x1(rf_scale_x1), .x2(rf_scale_x2)
        );
        waterfall_pixel_fetch fetch (
            .clk(clk), .reset(reset), .line_start(line_start), .y(y), .v_active(v_active),
            .top(spectrum_top), .bottom(spectrum_scale_top),
            .enable(mode_pixel && normal_mode_sync), .memory_online(waterfall_memory_online),
            .frame_toggle(waterfall_frame_toggle),
            .request_toggle(waterfall_read_toggle),
            .request_row(waterfall_read_row), .request_bank(waterfall_read_bank),
            .ack_toggle(waterfall_read_ack), .ack_has_data(waterfall_read_has_data),
            .display_bank(display_bank), .display_valid(display_valid)
        );
        waterfall_renderer #(
            .CENTER_LINE_WIDTH(WATERFALL_CENTER_LINE_WIDTH),
            .EDGE_LINE_WIDTH(WATERFALL_EDGE_LINE_WIDTH)
        ) renderer (
            .clk(clk), .reset(reset), .x_next(x_next), .y(y),
            .enable(mode_pixel && normal_mode_sync), .line_valid(display_valid),
            .left(spectrum_left), .right(spectrum_right),
            .top(spectrum_top), .bottom(spectrum_scale_top),
            .center_visible(center_visible), .left_visible(left_visible),
            .right_visible(right_visible), .shade_visible(shade_visible),
            .left_x(left_x), .right_x(right_x),
            .center_pixels(center_pixels), .left_pixels(left_pixels),
            .right_pixels(right_pixels),
            .shade_intensity(shade), .read_address(waterfall_read_address),
            .intensity(waterfall_intensity), .pixel_on(waterfall_on_s2),
            .rgb(waterfall_rgb_s2)
        );
        assign waterfall_display_bank = display_bank;
        assign waterfall_config_ack = config_ack;
        assign waterfall_mode_pixel = mode_pixel;
        assign rf_length0 = length0;
        assign rf_length1 = length1;
        assign rf_length2 = length2;
    end else begin : no_waterfall
        assign waterfall_mode_pixel = 0;
        assign waterfall_config_ack = 0;
        assign waterfall_frame_toggle = 0;
        assign waterfall_read_toggle = 0;
        assign waterfall_read_row = 0;
        assign waterfall_read_bank = 0;
        assign waterfall_display_bank = 0;
        assign waterfall_read_address = 0;
        assign waterfall_on_s2 = 0;
        assign waterfall_rgb_s2 = 0;
        assign rf_text_char = 0;
        assign rf_scale_x0 = 0; assign rf_scale_x1 = 0; assign rf_scale_x2 = 0;
        assign rf_length0 = 0; assign rf_length1 = 0; assign rf_length2 = 0;
    end endgenerate

    wire spectrum_text_on_s2;
    wire spectrum_value_pixel_on_s2;
    wire status_on_s2;
    spectrum_text_renderer #(.SDRAM_STATUS_ENABLE(SDRAM_STATUS_ENABLE),
                             .RF_ENABLE(WATERFALL_ENABLE)) spectrum_text (
        .clk(clk), .reset(reset),
        .x(x), .line_start(line_start), .y(y),
        .scale_top(spectrum_scale_top), .filter_top(spectrum_filter_top),
        .status_left(status_left), .status_top(status_top), .status(sdram_frame),
        .rf_mode(waterfall_mode_pixel),
        .rf_x0(rf_scale_x0), .rf_x1(rf_scale_x1), .rf_x2(rf_scale_x2),
        .rf_length0(rf_length0), .rf_length1(rf_length1), .rf_length2(rf_length2),
        .rf_char(rf_text_char), .rf_address(rf_text_address),
        .scale_x0(scale_x0), .scale_x1(scale_x1), .scale_x2(scale_x2),
        .scale_x3(scale_x3), .scale_x4(scale_x4),
        .width_label_x(width_label_x), .width_value_x(width_value_x),
        .shift_label_x(shift_label_x), .shift_value_x(shift_value_x),
        .notch_label_x(notch_label_x), .notch_value_x(notch_value_x),
        .contour_label_x(contour_label_x), .contour_value_x(contour_value_x),
        .width_length(width_length_pixel), .shift_length(shift_length_pixel),
        .notch_length(notch_text_length_pixel),
        .contour_length(contour_text_length_pixel),
        .text_char(spectrum_text_char),
        .text_address(spectrum_text_address),
        .pixel_on(spectrum_text_on_s2),
        .value_pixel_on(spectrum_value_pixel_on_s2), .status_pixel_on(status_on_s2)
    );

    reg filter_text_on_s3 = 0;
    reg [23:0] filter_text_rgb_s3 = 0;
    always @(posedge clk) begin
        if (reset) begin
            filter_text_on_s3 <= 0;
            filter_text_rgb_s3 <= 0;
        end else begin
            filter_text_on_s3 <= spectrum_text_on_s2;
            filter_text_rgb_s3 <= spectrum_value_pixel_on_s2
                ? 24'hE4EEF8 : 24'h7FAFC8;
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
            separator_s1 <= spectrum_display_enable && !waterfall_mode_pixel &&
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

    wire status_panel_on_s2;
    wire [23:0] status_panel_rgb_s2;
    status_panel_line_renderer status_panel (
        .clk(clk), .reset(reset), .x(x), .h_active(h_active), .next_y(y_next),
        .panel_visible(status_panel_visible_pixel),
        .panel_count(status_panel_count_pixel),
        .clip_left(status_panel_clip_left), .clip_top(status_panel_clip_top),
        .clip_right(status_panel_clip_right), .clip_bottom(status_panel_clip_bottom),
        .order_address(status_order_address), .order_data(status_order_data),
        .descriptor_address(status_descriptor_address), .descriptor(status_descriptor),
        .text_address(status_text_address), .text_data(status_text_data),
        .pixel_on(status_panel_on_s2),
        .color(status_panel_rgb_s2)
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
        .spectrum_enable(spectrum_display_enable && !waterfall_mode_pixel),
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

    wire spectrum_section_on_s3 = panel_enable &&
        (spectrum_on_s2 | waterfall_on_s2 | filter_text_on_s3 | separator_s3);
    wire [23:0] spectrum_section_rgb_s3 =
        waterfall_mode_pixel && waterfall_on_s2 ? waterfall_rgb_s2 :
        !waterfall_mode_pixel && spectrum_on_s2 ? spectrum_rgb_s2 :
        filter_text_on_s3 ? filter_text_rgb_s3 :
        separator_s3 ? 24'h24404F : 24'h000000;

    // Delay lines aligning every branch at stage N-1, ahead of the
    // registered output stage N.
    reg [N-1:1] hsync_d = {(N-1){1'b1}};
    reg [N-1:1] vsync_d = {(N-1){1'b1}};
    reg [N-1:1] active_d = 0;
    reg [N-1:3] text_d = 0;
    reg [N-1:3] freq_d = 0;
    reg [N-1:3] alert_d = 0;
    reg [N-1:3] status_d = 0;
    reg [N-1:3] status_panel_d = 0;
    reg [N-1:2] border_d = 0;
    reg [N-1:2] fill_d = 0;
    reg [N-1:3] spectrum_section_d = 0;
    reg [7:0] text_color_d [3:N-1];
    reg [23:0] freq_color_d [1:N-1];
    reg [23:0] alert_color_d [1:N-1];
    reg [23:0] status_panel_color_d [3:N-1];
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
        for (i = 3; i <= N - 1; i = i + 1)
            status_panel_color_d[i] = 0;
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
            status_d <= 0;
            status_panel_d <= 0;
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
            for (i = 3; i <= N - 1; i = i + 1)
                status_panel_color_d[i] <= 0;
        end else begin
            hsync_d <= {hsync_d[N-2:1], hsync_now};
            vsync_d <= {vsync_d[N-2:1], vsync_now};
            active_d <= {active_d[N-2:1], active_now};
            text_d <= {text_d[N-2:3], text_on_s2};
            freq_d <= {freq_d[N-2:3], freq_on_s2};
            alert_d <= {alert_d[N-2:3], alert_on_s2 && alert_phase_frame};
            status_d <= {status_d[N-2:3], status_on_s2};
            status_panel_d <= {status_panel_d[N-2:3], status_panel_on_s2};
            border_d <= {border_d[N-2:2], border_s1};
            fill_d <= {fill_d[N-2:2], fill_s1};
            spectrum_section_d <= {spectrum_section_d[N-2:3], spectrum_section_on_s3};
            spectrum_section_rgb_d[3] <= spectrum_section_rgb_s3;
            for (i = 4; i <= N - 1; i = i + 1)
                spectrum_section_rgb_d[i] <= spectrum_section_rgb_d[i-1];
            text_color_d[3] <= text_color_s2;
            for (i = 4; i <= N - 1; i = i + 1)
                text_color_d[i] <= text_color_d[i-1];
            status_panel_color_d[3] <= status_panel_rgb_s2;
            for (i = 4; i <= N - 1; i = i + 1)
                status_panel_color_d[i] <= status_panel_color_d[i-1];
            freq_color_d[1] <= frequency_color_pixel;
            alert_color_d[1] <= alert_color_pixel;
            for (i = 2; i <= N - 1; i = i + 1) begin
                freq_color_d[i] <= freq_color_d[i-1];
                alert_color_d[i] <= alert_color_d[i-1];
            end
            hsync <= hsync_d[N-1];
            vsync <= vsync_d[N-1];
            active <= active_d[N-1];
            rgb <= status_panel_d[N-1] ? status_panel_color_d[N-1] :
                   status_d[N-1] ? (sdram_frame == 2 ? 24'h00ff00 :
                                     sdram_frame == 3 ? 24'hff0000 : 24'hffffff) :
                   text_d[N-1] ? expand332(text_color_d[N-1]) :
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
