`default_nettype none

module waterfall_renderer #(
    parameter integer CENTER_LINE_WIDTH = 3,
    parameter integer EDGE_LINE_WIDTH = 2
) (
    input wire clk, input wire reset,
    input wire [11:0] x_next, input wire [11:0] y,
    input wire enable, input wire line_valid,
    input wire [11:0] left, right, top, bottom,
    input wire center_visible, left_visible, right_visible, shade_visible,
    input wire [11:0] left_x, right_x,
    input wire [CENTER_LINE_WIDTH*12-1:0] center_pixels,
    input wire [EDGE_LINE_WIDTH*12-1:0] left_pixels, right_pixels,
    input wire [7:0] shade_intensity,
    output wire [10:0] read_address,
    input wire [7:0] intensity,
    output reg pixel_on = 0, output reg [23:0] rgb = 0
);
    reg [10:0] column = 0;
    wire in_x = x_next >= left && x_next < right;
    assign read_address = x_next == left ? 0 : column;

    reg in_s1 = 0, center_s1 = 0, edge_s1 = 0, shade_s1 = 0, valid_s1 = 0;
    reg in_s2 = 0, center_s2 = 0, edge_s2 = 0, shade_s2 = 0;
    reg [23:0] color_s2 = 0;
    reg [7:0] shade_s2_intensity = 0;
    wire [CENTER_LINE_WIDTH-1:0] center_pixel_match;
    wire [EDGE_LINE_WIDTH-1:0] left_pixel_match, right_pixel_match;
    genvar pixel_index;

    generate
        for (pixel_index = 0; pixel_index < CENTER_LINE_WIDTH; pixel_index = pixel_index + 1) begin : center_match
            assign center_pixel_match[pixel_index] =
                x_next == center_pixels[pixel_index*12 +: 12];
        end
        for (pixel_index = 0; pixel_index < EDGE_LINE_WIDTH; pixel_index = pixel_index + 1) begin : edge_match
            assign left_pixel_match[pixel_index] =
                x_next == left_pixels[pixel_index*12 +: 12];
            assign right_pixel_match[pixel_index] =
                x_next == right_pixels[pixel_index*12 +: 12];
        end
    endgenerate

    function [23:0] palette;
        input [7:0] value;
        reg [5:0] t;
        reg [7:0] r, g, b;
        begin
            t = value[5:0];
            case (value[7:6])
                0: begin r = 0; g = {3'b0, t[5:1]}; b = 8'd16 + t; end
                1: begin r = 0; g = 8'd32 + {1'b0, t, 1'b0}; b = 8'd80 + t; end
                2: begin r = {1'b0, t, 1'b0}; g = 8'd160 + t;
                         b = 8'd144 - {1'b0, t, 1'b0}; end
                default: begin r = 8'd128 + {1'b0, t, 1'b0};
                               g = 8'd224 + {3'b0, t[5:1]};
                               b = 8'd16 + {1'b0, t, 1'b0} + t; end
            endcase
            palette = {r, g, b};
        end
    endfunction

    function [7:0] saturating_add;
        input [7:0] base, increment;
        reg [8:0] sum;
        begin
            sum = {1'b0, base} + {1'b0, increment};
            saturating_add = sum[8] ? 8'hff : sum[7:0];
        end
    endfunction

    always @(posedge clk) begin
        if (reset) begin
            column <= 0;
            in_s1 <= 0; center_s1 <= 0; edge_s1 <= 0; shade_s1 <= 0; valid_s1 <= 0;
            in_s2 <= 0; center_s2 <= 0; edge_s2 <= 0; shade_s2 <= 0;
            color_s2 <= 0; shade_s2_intensity <= 0;
            pixel_on <= 0; rgb <= 0;
        end else begin
            if (x_next == left) column <= 1;
            else if (in_x) column <= column + 1'b1;
            in_s1 <= enable && in_x && y >= top && y < bottom;
            center_s1 <= center_visible && (|center_pixel_match);
            edge_s1 <= (left_visible &&
                        (|left_pixel_match)) ||
                       (right_visible &&
                        (|right_pixel_match));
            shade_s1 <= shade_visible && x_next >= left_x && x_next <= right_x;
            valid_s1 <= line_valid;
            in_s2 <= in_s1;
            center_s2 <= center_s1;
            edge_s2 <= edge_s1;
            shade_s2 <= shade_s1;
            shade_s2_intensity <= shade_intensity;
            color_s2 <= palette(valid_s1 ? intensity : 8'd0);
            pixel_on <= in_s2;
            if (center_s2)
                rgb <= 24'hffffff;
            else if (edge_s2)
                rgb <= 24'hff9000;
            else if (shade_s2)
                rgb <= {saturating_add(color_s2[23:16], {2'b0, shade_s2_intensity[7:2]}),
                        saturating_add(color_s2[15:8], {3'b0, shade_s2_intensity[7:3]}),
                        saturating_add(color_s2[7:0], {4'b0, shade_s2_intensity[7:4]})};
            else
                rgb <= color_s2;
        end
    end
endmodule

`default_nettype wire
