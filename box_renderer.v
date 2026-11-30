`default_nettype none

// Rounded frame renderer. The vertical position is decoded once per scanline
// and the horizontal position is tracked with an up counter and a mirrored
// down counter, so the per-pixel logic reduces to small-constant compares.
//
// Output alignment: border/fill are stage-1 signals.
module box_renderer(
    input wire clk,
    input wire reset,
    input wire [11:0] x_next,
    input wire line_start,
    input wire [11:0] y,
    // Registered geometry from the layout engine
    input wire enable,
    input wire [11:0] left,
    input wire [11:0] top,
    input wire [11:0] width,
    output reg border = 0,
    output reg fill = 0
);
    localparam [11:0] BOX_HEIGHT = 12'd160;
    localparam [11:0] FRAME_BORDER = 12'd3;
    localparam [11:0] CORNER_RADIUS = 12'd12;

    // Per-line vertical decode.
    reg in_rows = 0;
    reg [7:0] box_y = 0;
    reg [7:0] box_bottom_y = 0;
    wire [11:0] y_diff = y - top;

    // Horizontal scan counters (stage 0).
    reg [11:0] box_x = 0;
    reg [11:0] box_right_x = 0;
    reg running = 0;

    always @(posedge clk) begin
        if (reset) begin
            in_rows <= 0;
            box_y <= 0;
            box_bottom_y <= 0;
            box_x <= 0;
            box_right_x <= 0;
            running <= 0;
        end else begin
            if (line_start) begin
                in_rows <= enable && y >= top && y < top + BOX_HEIGHT;
                box_y <= y_diff[7:0];
                box_bottom_y <= BOX_HEIGHT[7:0] - 8'd1 - y_diff[7:0];
            end
            if (x_next == left && enable && width != 0) begin
                box_x <= 0;
                box_right_x <= width - 1'b1;
                running <= 1;
            end else if (running) begin
                if (box_x == width - 1'b1) begin
                    running <= 0;
                end else begin
                    box_x <= box_x + 1'b1;
                    box_right_x <= box_right_x - 1'b1;
                end
            end
        end
    end

    wire in_box = running && in_rows;
    wire in_top_left = box_x < CORNER_RADIUS && box_y < CORNER_RADIUS[7:0] &&
                       box_x[3:0] < corner_start(box_y[3:0]);
    wire in_top_right = box_right_x < CORNER_RADIUS &&
                        box_y < CORNER_RADIUS[7:0] &&
                        box_right_x[3:0] < corner_start(box_y[3:0]);
    wire in_bottom_left = box_x < CORNER_RADIUS &&
                          box_bottom_y < CORNER_RADIUS[7:0] &&
                          box_x[3:0] < corner_start(box_bottom_y[3:0]);
    wire in_bottom_right = box_right_x < CORNER_RADIUS &&
                           box_bottom_y < CORNER_RADIUS[7:0] &&
                           box_right_x[3:0] < corner_start(box_bottom_y[3:0]);
    wire in_rounded_box = in_box && !in_top_left && !in_top_right &&
                          !in_bottom_left && !in_bottom_right;
    wire box_border = in_rounded_box &&
                      (box_x < FRAME_BORDER || box_right_x < FRAME_BORDER ||
                       box_y < FRAME_BORDER[7:0] ||
                       box_bottom_y < FRAME_BORDER[7:0]);

    always @(posedge clk) begin
        if (reset) begin
            border <= 0;
            fill <= 0;
        end else begin
            border <= box_border;
            fill <= in_rounded_box && !box_border;
        end
    end

    function [3:0] corner_start;
        input [3:0] corner_row;
        begin
            case (corner_row)
                4'd4: corner_start = 4'd11;
                4'd5: corner_start = 4'd10;
                4'd6: corner_start = 4'd9;
                4'd7: corner_start = 4'd8;
                4'd8: corner_start = 4'd7;
                4'd9: corner_start = 4'd6;
                4'd10: corner_start = 4'd5;
                4'd11: corner_start = 4'd3;
                default: corner_start = 4'd12;
            endcase
        end
    endfunction
endmodule

`default_nettype wire
