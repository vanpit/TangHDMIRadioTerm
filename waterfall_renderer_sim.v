`timescale 1ns/1ps
`default_nettype none

module waterfall_renderer_sim;
    reg clk = 0, reset = 1, enable = 1, line_valid = 1;
    reg [11:0] x = 0, y = 5;
    wire [10:0] read_address;
    reg [7:0] intensity = 0;
    wire pixel_on;
    wire [23:0] rgb;
    integer n;
    reg [11:0] previous0 = 0, previous1 = 0;
    always #5 clk = ~clk;
    always @(posedge clk) intensity <= read_address * 8;
    waterfall_renderer dut (
        .clk(clk), .reset(reset), .x_next(x), .y(y),
        .enable(enable), .line_valid(line_valid),
        .left(12'd4), .right(12'd12), .top(12'd5), .bottom(12'd6),
        .center_visible(1'b1), .left_visible(1'b1), .right_visible(1'b1),
        .shade_visible(1'b1), .center_x(12'd6), .left_x(12'd6),
        .right_x(12'd9), .shade_intensity(8'd128),
        .read_address(read_address), .intensity(intensity),
        .pixel_on(pixel_on), .rgb(rgb)
    );
    initial begin
        repeat (3) @(negedge clk); reset = 0;
        for (n = 0; n < 16; n = n + 1) begin
            @(negedge clk); x = n;
            @(posedge clk); #1;
            if (n >= 2) begin
                if (pixel_on !== (previous1 >= 4 && previous1 < 12))
                    $fatal(1, "Pixel alignment error at %0d", previous1);
                if (previous1 == 6 && rgb !== 24'hffffff)
                    $fatal(1, "Center must win over boundary");
                if (previous1 == 9 && rgb !== 24'hff9000)
                    $fatal(1, "Band boundary missing");
                if (previous1 == 4 && rgb !== 24'h000010)
                    $fatal(1, "First sample/palette misaligned: %h", rgb);
                if (previous1 == 7 && rgb[23:16] == 0)
                    $fatal(1, "Band tint missing");
            end
            previous1 = previous0;
            previous0 = x;
        end
        @(negedge clk); enable = 0;
        repeat (4) @(posedge clk);
        #1;
        if (pixel_on) $fatal(1, "Disabled waterfall still renders");
        $display("PASS: waterfall pixel alignment, overlay priority and palette");
        $finish;
    end
endmodule

`default_nettype wire
