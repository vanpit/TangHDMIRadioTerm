`timescale 1ns/1ps
`default_nettype none
module waterfall_overlay_layout_sim;
    reg clk = 0, reset = 1, vblank = 0;
    reg [3:0] flags = 4'hf;
    reg [31:0] center = 32'd32768, left = -32'sd65536, right = 32'd131072;
    reg [11:0] graph_left = 12'd64, graph_right = 12'd1216;
    wire center_visible, left_visible, right_visible, shade_visible;
    wire [35:0] center_pixels;
    wire [23:0] left_pixels, right_pixels;
    wire [11:0] center_x = center_pixels[23:12];
    wire [11:0] left_x = left_pixels[23:12];
    wire [11:0] right_x = right_pixels[23:12];
    reg [4:0] middle_length = 0, right_length = 16;
    wire [11:0] scale_x0, scale_x1, scale_x2;
    always #5 clk = ~clk;
    waterfall_overlay_layout dut (
        .clk(clk), .reset(reset), .vblank(vblank), .flags(flags),
        .center(center), .left(left), .right(right), .graph_left(graph_left),
        .graph_right(graph_right),
        .center_visible(center_visible), .left_visible(left_visible),
        .right_visible(right_visible), .shade_visible(shade_visible),
        .center_pixels(center_pixels), .left_pixels(left_pixels),
        .right_pixels(right_pixels)
    );
    waterfall_scale_layout scale (
        .clk(clk), .reset(reset), .vblank(vblank),
        .graph_left(12'd64), .graph_right(12'd1216),
        .middle_length(middle_length), .right_length(right_length),
        .x0(scale_x0), .x1(scale_x1), .x2(scale_x2)
    );
    initial begin
        repeat (2) @(negedge clk); reset = 0;
        repeat (2) @(negedge clk);
        if (center_visible || shade_visible) $fatal(1, "Changed outside vblank");
        vblank = 1;
        @(negedge clk); vblank = 0;
        if (!center_visible || left_visible || right_visible || !shade_visible ||
            center_x != 639 || left_x != 64 || right_x != 1215)
            $fatal(1, "Clipping/position incorrect: %d %d %d", center_x, left_x, right_x);
        if (center_pixels[11:0] != 638 || center_pixels[23:12] != 639 ||
            center_pixels[35:24] != 640 || left_pixels[11:0] != 64 ||
            left_pixels[23:12] != 64 || right_pixels[11:0] != 1214 ||
            right_pixels[23:12] != 1215)
            $fatal(1, "Line width or graph-edge clipping incorrect");
        if (scale_x0 != 64 || scale_x1 != 640 || scale_x2 != 1024)
            $fatal(1, "Empty and maximum-length RF scale alignment incorrect");
        middle_length = 16; right_length = 0;
        left = 32'd50000; right = 32'd10000; center = -32'sd1;
        repeat (2) @(negedge clk);
        if (!center_visible || !shade_visible) $fatal(1, "Changed in active frame");
        if (scale_x1 != 640 || scale_x2 != 1024)
            $fatal(1, "RF scale changed in active frame");
        vblank = 1;
        @(negedge clk); vblank = 0;
        if (center_visible || shade_visible || !left_visible || !right_visible)
            $fatal(1, "Out-of-range/reversed band handling failed");
        if (scale_x1 != 544 || scale_x2 != 1216)
            $fatal(1, "RF scale positions did not commit at vblank");
        center = 0; left = 0; right = 32'd65536;
        repeat (2) @(negedge clk);
        vblank = 1;
        @(negedge clk); vblank = 0;
        if (center_pixels[11:0] != 64 || center_pixels[23:12] != 64 ||
            center_pixels[35:24] != 65 || left_pixels[11:0] != 64 ||
            left_pixels[23:12] != 64 || right_pixels[11:0] != 1214 ||
            right_pixels[23:12] != 1215)
            $fatal(1, "Line clipping failed at both graph boundaries");
        vblank = 1;
        center = 32'd32768; left = 0; right = 32'd65536;
        graph_left = 100; graph_right = 1252; flags = 4'b1011;
        repeat (3) @(negedge clk);
        if (center_x != 675 || left_x != 100 || right_x != 1251 ||
            !center_visible || !left_visible || right_visible || !shade_visible ||
            center_pixels[11:0] != 674 || center_pixels[35:24] != 676)
            $fatal(1, "Pipelined geometry and visibility did not commit together");
        vblank = 0;
        center = 0; graph_left = 64; graph_right = 1216; flags = 0;
        repeat (4) @(negedge clk);
        if (center_x != 675 || !center_visible || !shade_visible)
            $fatal(1, "Pipelined geometry changed outside vblank");
        $display("PASS: normalized overlay clipping and vblank commit");
        $finish;
    end
endmodule
`default_nettype wire
