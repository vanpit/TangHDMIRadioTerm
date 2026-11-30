`default_nettype none

// Pixel/line counters and raw (stage-0) sync decoding. The registered sync
// delay lines live in video.v so they can share the PIPELINE_DELAY parameter.
module video_timing(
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
    output reg [11:0] x = 0,
    output reg [11:0] y = 0,
    output wire [11:0] x_next,
    output wire [11:0] y_next,
    output wire line_start,
    output wire line_end,
    output wire vblank,
    output wire hsync_now,
    output wire vsync_now,
    output wire active_now
);
    assign line_end = x == h_total - 1'b1;
    assign line_start = x == 12'd0;
    assign x_next = line_end ? 12'd0 : x + 1'b1;
    assign y_next = y == v_total - 1'b1 ? 12'd0 : y + 1'b1;
    assign vblank = y >= v_active;
    assign hsync_now = (x >= h_sync_start && x < h_sync_end) == h_sync_positive;
    assign vsync_now = (y >= v_sync_start && y < v_sync_end) == v_sync_positive;
    assign active_now = x < h_active && y < v_active;

    always @(posedge clk) begin
        if (reset) begin
            x <= 0;
            y <= 0;
        end else if (line_end) begin
            x <= 0;
            y <= y_next;
        end else begin
            x <= x + 1'b1;
        end
    end
endmodule

`default_nettype wire
