`default_nettype none

module spectrum_renderer(
    input wire clk,
    input wire reset,
    input wire [11:0] x_next,
    input wire [11:0] y,
    input wire [11:0] spectrum_left,
    input wire [11:0] spectrum_top,
    input wire [11:0] spectrum_height,
    input wire [11:0] spectrum_right,
    input wire [11:0] grid_x0,
    input wire [11:0] grid_x05,
    input wire [11:0] grid_x1,
    input wire [11:0] grid_x15,
    input wire [11:0] grid_x2,
    input wire [11:0] grid_x25,
    input wire [11:0] grid_x3,
    input wire [11:0] grid_x35,
    input wire [11:0] grid_x4,
    input wire [11:0] grid_y0,
    input wire [11:0] grid_y1,
    input wire [11:0] grid_y2,
    input wire [11:0] grid_y3,
    input wire [11:0] grid_y4,
    input wire spectrum_enable,
    input wire spectrum_passband_enable,
    input wire [11:0] passband_x_left,
    input wire [11:0] passband_x_right,
    input wire spectrum_notch_enable,
    input wire [11:0] notch_x,
    input wire [11:0] notch_x_left,
    input wire [11:0] notch_x_right,
    input wire spectrum_contour_enable,
    input wire [11:0] contour_x_left,
    input wire [11:0] contour_x_right,
    input wire [7:0] amplitude,
    input wire fresh_frame,
    output wire [10:0] read_addr,
    output reg pixel_on = 0,
    output reg [23:0] rgb = 0
);
    localparam [23:0] COLOR_NOTCH = 24'hFF3030;
    localparam [23:0] COLOR_CONTOUR = 24'h3AABC0;
    localparam [23:0] COLOR_SPECTRUM = 24'h8FDFFF;
    localparam [23:0] COLOR_PASSBAND_EDGE = 24'h48CC82;
    localparam [23:0] COLOR_PASSBAND_GRID = 24'h315249;
    localparam [23:0] COLOR_GRID = 24'h14212C;
    localparam [23:0] COLOR_PASSBAND_FILL = 24'h206C65;
    localparam [23:0] COLOR_PASSBAND_BACKGROUND = 24'h164D36;
    localparam [23:0] COLOR_GRAPH_FILL = 24'h082B55;
    localparam [23:0] COLOR_GRAPH_BACKGROUND = 24'h020508;

    reg running = 0;
    reg [10:0] phase_acc = 0;
    reg [9:0] point_index = 0;
    wire [11:0] phase_sum = {1'b0, phase_acc} + 12'd1024;
    wire [11:0] phase_reduced = phase_sum - 12'd1152;
    wire [14:0] amplitude_times72 =
        ({7'b0, amplitude} << 6) + ({7'b0, amplitude} << 3);
    assign read_addr = (x_next == spectrum_left) ? 11'd0 : {1'b0, point_index};

    reg [11:0] y_s1 = 0;
    reg in_graph_s1 = 0;
    reg passband_s1 = 0;
    reg passband_edge_s1 = 0;
    reg notch_s1 = 0;
    reg contour_s1 = 0;
    reg grid_s1 = 0;
    reg fresh_s1 = 0;
    reg [11:0] y_s2 = 0;
    reg in_graph_s2 = 0;
    reg passband_s2 = 0;
    reg passband_edge_s2 = 0;
    reg notch_s2 = 0;
    reg contour_s2 = 0;
    reg grid_s2 = 0;
    reg fresh_s2 = 0;
    reg [14:0] amplitude_times72_s2 = 0;

    wire graph_x = x_next >= spectrum_left && x_next < spectrum_right;
    wire grid_x = x_next == grid_x0 || x_next == grid_x05 ||
                  x_next == grid_x1 || x_next == grid_x15 ||
                  x_next == grid_x2 || x_next == grid_x25 ||
                  x_next == grid_x3 || x_next == grid_x35 ||
                  x_next == grid_x4;
    wire grid_y = y == grid_y0 || y == grid_y1 || y == grid_y2 ||
                  y == grid_y3 || y == grid_y4;

    always @(posedge clk) begin
        if (reset) begin
            running <= 0;
            phase_acc <= 0;
            point_index <= 0;
        end else begin
            if (x_next == spectrum_left && spectrum_enable) begin
                running <= 1;
                phase_acc <= 11'd1024;
                point_index <= 0;
            end else if (running && graph_x) begin
                if (phase_sum >= 12'd1152) begin
                    phase_acc <= phase_reduced[10:0];
                    if (point_index != 1023)
                        point_index <= point_index + 1'b1;
                end else begin
                    phase_acc <= phase_sum[10:0];
                end
            end else begin
                running <= 0;
            end
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            y_s1 <= 0;
            in_graph_s1 <= 0;
            passband_s1 <= 0;
            passband_edge_s1 <= 0;
            notch_s1 <= 0;
            contour_s1 <= 0;
            grid_s1 <= 0;
            fresh_s1 <= 0;
            y_s2 <= 0;
            in_graph_s2 <= 0;
            passband_s2 <= 0;
            passband_edge_s2 <= 0;
            notch_s2 <= 0;
            contour_s2 <= 0;
            grid_s2 <= 0;
            fresh_s2 <= 0;
            amplitude_times72_s2 <= 0;
        end else begin
            y_s1 <= y;
            in_graph_s1 <= spectrum_enable && graph_x &&
                           y >= spectrum_top &&
                           y < spectrum_top + spectrum_height;
            passband_s1 <= spectrum_passband_enable &&
                           x_next >= passband_x_left && x_next < passband_x_right;
            passband_edge_s1 <= spectrum_passband_enable &&
                (x_next == passband_x_left || x_next == passband_x_right);
            notch_s1 <= spectrum_notch_enable &&
                        (x_next == notch_x || x_next == notch_x_left ||
                         x_next == notch_x_right);
            contour_s1 <= spectrum_contour_enable &&
                          x_next >= contour_x_left && x_next < contour_x_right &&
                          ((x_next & 12'd7) == 0);
            grid_s1 <= grid_x || grid_y;
            fresh_s1 <= fresh_frame;
            y_s2 <= y_s1;
            in_graph_s2 <= in_graph_s1;
            passband_s2 <= passband_s1;
            passband_edge_s2 <= passband_edge_s1;
            notch_s2 <= notch_s1;
            contour_s2 <= contour_s1;
            grid_s2 <= grid_s1;
            fresh_s2 <= fresh_s1;
            amplitude_times72_s2 <= amplitude_times72;
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            pixel_on <= 0;
            rgb <= 0;
        end else begin
            if (!in_graph_s2) begin
                pixel_on <= 0;
                rgb <= 0;
            end else if (notch_s2) begin
                pixel_on <= 1;
                rgb <= COLOR_NOTCH;
            end else if (fresh_s2 &&
                         y_s2 == 12'd655 - {5'b0, amplitude_times72_s2[14:8]}) begin
                pixel_on <= 1;
                rgb <= COLOR_SPECTRUM;
            end else if (passband_edge_s2) begin
                pixel_on <= 1;
                rgb <= COLOR_PASSBAND_EDGE;
            end else if (contour_s2) begin
                pixel_on <= 1;
                rgb <= COLOR_CONTOUR;
            end else if (grid_s2) begin
                pixel_on <= 1;
                rgb <= passband_s2 ? COLOR_PASSBAND_GRID : COLOR_GRID;
            end else if (passband_s2 && fresh_s2 &&
                         y_s2 > 12'd655 - {5'b0, amplitude_times72_s2[14:8]}) begin
                pixel_on <= 1;
                rgb <= COLOR_PASSBAND_FILL;
            end else if (passband_s2) begin
                pixel_on <= 1;
                rgb <= COLOR_PASSBAND_BACKGROUND;
            end else if (fresh_s2 &&
                         y_s2 > 12'd655 - {5'b0, amplitude_times72_s2[14:8]}) begin
                pixel_on <= 1;
                rgb <= COLOR_GRAPH_FILL;
            end else begin
                pixel_on <= 1;
                rgb <= COLOR_GRAPH_BACKGROUND;
            end
        end
    end
endmodule

`default_nettype wire
