`timescale 1ns/1ps
`default_nettype none

module video_sim;
    reg clk = 0;
    reg reset = 0;
    reg [127:0] callsign = {16{8'h20}};
    reg [4:0] callsign_length = 0;
    reg [127:0] frequency = {16{8'h20}};
    reg [4:0] frequency_length = 0;
    wire hsync, vsync, active;
    wire [23:0] rgb;

    always #5 clk = ~clk;

    video dut (
        .clk(clk), .reset(reset),
        .h_active(12'd640), .h_total(12'd800),
        .h_sync_start(12'd656), .h_sync_end(12'd752),
        .h_sync_positive(1'b0),
        .v_active(12'd480), .v_total(12'd525),
        .v_sync_start(12'd490), .v_sync_end(12'd492),
        .v_sync_positive(1'b0),
        .callsign(callsign), .callsign_length(callsign_length),
        .frequency(frequency), .frequency_length(frequency_length),
        .hsync(hsync), .vsync(vsync), .active(active), .rgb(rgb)
    );

    initial begin
        dut.x = 12'd80;
        dut.y = 12'd0;
        #1;
        if (!dut.in_logo || dut.logo_size != 480 || dut.logo_address != 0)
            $fatal(1, "Enlarged logo was not centered in the startup state");

        callsign_length = 6;
        frequency_length = 11;
        callsign[127 -: 8] = "A";
        #1;
        if (dut.font_scale != 12)
            $fatal(1, "A six-character callsign did not use 200%% font scale");

        dut.x = 12'd120;
        dut.y = 12'd200;
        #1;
        if (!dut.in_text)
            $fatal(1, "A glyph's lit pixel was not rendered");

        dut.x = 12'd108;
        #1;
        if (dut.in_text)
            $fatal(1, "A glyph's unlit pixel was rendered");

        dut.x = 12'd88;
        dut.y = 12'd240;
        #1;
        if (!dut.box_border)
            $fatal(1, "Gray frame border was not rendered");

        dut.x = 12'd98;
        #1;
        if (!dut.in_rounded_box || dut.box_border)
            $fatal(1, "Dark box interior was not rendered");

        dut.x = 12'd88;
        dut.y = 12'd172;
        #1;
        if (dut.in_rounded_box)
            $fatal(1, "Top-left rounded corner was not clipped");

        frequency = 128'h3134342E333030204D687A0000000000;
        @(negedge clk);
        dut.x = 12'd134;
        dut.y = 12'd320;
        #1;
        if (!dut.in_frequency || dut.frequency_pixel_size != 6)
            $fatal(1, "Frequency was not positioned at half the callsign scale");
        @(posedge clk);
        #1;
        if (!dut.frequency_stage)
            $fatal(1, "Frequency pixel was not latched for display");
        @(posedge clk);
        #1;
        if (rgb !== 24'h4080ff)
            $fatal(1, "Frequency text was not rendered blue");

        callsign_length = 16;
        #1;
        if (dut.font_scale != 6 || dut.box_width > 640 ||
            dut.frequency_pixel_size != 3)
            $fatal(1, "A long callsign was not scaled to fit the display");

        dut.x = 12'd504;
        dut.y = 12'd16;
        #1;
        if (!dut.in_logo || dut.logo_size != 120 || dut.logo_address != 0)
            $fatal(1, "Logo was not placed at the top-right");

        callsign_length = 0;
        frequency_length = 0;
        dut.x = 12'd80;
        dut.y = 12'd0;
        #1;
        if (!dut.in_logo || dut.logo_size != 480 || dut.logo_address != 0)
            $fatal(1, "Enlarged logo was not centered when entries were cleared");

        dut.x = 12'd81;
        dut.y = 12'd1;
        #1;
        if (!dut.in_logo || dut.logo_address != 0)
            $fatal(1, "Logo pixels were not enlarged equally in both dimensions");

        dut.x = 12'd82;
        dut.y = 12'd2;
        #1;
        if (!dut.in_logo || dut.logo_address != 16'd241)
            $fatal(1, "Logo source pixels were not mapped at 2x scale");

        dut.x = 12'd559;
        dut.y = 12'd479;
        #1;
        if (!dut.in_logo || dut.logo_address != 16'd57599)
            $fatal(1, "Centered logo did not preserve the source image dimensions");

        dut.x = 12'd560;
        #1;
        if (dut.in_logo)
            $fatal(1, "Centered logo exceeded its 480-pixel width");

        dut.x = 12'd79;
        dut.y = 12'd0;
        #1;
        if (dut.in_logo)
            $fatal(1, "Centered logo exceeded its left boundary");

        $display("PASS: callsign rendering, rounded frame, and aspect-preserving logo sizing");
        $finish;
    end
endmodule

`default_nettype wire
