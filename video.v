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

    video_layout layout (
        .clk(clk), .reset(reset), .vblank(vblank),
        .h_active(h_active), .v_active(v_active),
        .callsign_length(callsign_length),
        .frequency_length(frequency_length),
        .alert_length(alert_length),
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
        .alert_left(alert_left), .alert_top(alert_top)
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
    reg [7:0] text_color_d [3:N-1];
    reg [23:0] freq_color_d [1:N-1];
    reg [23:0] alert_color_d [1:N-1];
    integer i;

    initial begin
        for (i = 3; i <= N - 1; i = i + 1)
            text_color_d[i] = 0;
        for (i = 1; i <= N - 1; i = i + 1) begin
            freq_color_d[i] = 0;
            alert_color_d[i] = 0;
        end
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
            for (i = 3; i <= N - 1; i = i + 1)
                text_color_d[i] <= 0;
            for (i = 1; i <= N - 1; i = i + 1) begin
                freq_color_d[i] <= 0;
                alert_color_d[i] <= 0;
            end
        end else begin
            hsync_d <= {hsync_d[N-2:1], hsync_now};
            vsync_d <= {vsync_d[N-2:1], vsync_now};
            active_d <= {active_d[N-2:1], active_now};
            text_d <= {text_d[N-2:3], text_on_s2};
            freq_d <= {freq_d[N-2:3], freq_on_s2};
            alert_d <= {alert_d[N-2:3], alert_on_s2 && alert_phase_frame};
            border_d <= {border_d[N-2:2], border_s1};
            fill_d <= {fill_d[N-2:2], fill_s1};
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
