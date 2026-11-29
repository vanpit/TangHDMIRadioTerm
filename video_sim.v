`timescale 1ns/1ps
`default_nettype none

module video_sim;
    reg clk = 0;
    reg reset = 0;
    reg [127:0] callsign = {16{8'h20}};
    reg [4:0] callsign_length = 0;
    reg [127:0] callsign_colors = {16{8'hff}};
    reg [127:0] frequency = {16{8'h20}};
    reg [4:0] frequency_length = 0;
    reg [23:0] frequency_color = 24'h4080ff;
    wire hsync, vsync, active;
    wire [23:0] rgb;

    always #5 clk = ~clk;

    video dut (
        .clk(clk), .reset(reset),
        .h_active(12'd1280), .h_total(12'd1650),
        .h_sync_start(12'd1390), .h_sync_end(12'd1430),
        .h_sync_positive(1'b1),
        .v_active(12'd720), .v_total(12'd750),
        .v_sync_start(12'd725), .v_sync_end(12'd730),
        .v_sync_positive(1'b1),
        .callsign(callsign), .callsign_length(callsign_length),
        .callsign_colors(callsign_colors),
        .frequency(frequency), .frequency_length(frequency_length),
        .frequency_color(frequency_color),
        .hsync(hsync), .vsync(vsync), .active(active), .rgb(rgb)
    );

    task check_logo_line;
        input integer row;
        input integer corner;
        integer cycle;
        integer expected_x;
        integer expected_y;
        integer left;
        integer top;
        integer size;
        integer address;
        integer run_left;
        integer index;
        reg expected_active;
        reg [23:0] expected_rgb;
        begin
            @(negedge clk);
            reset = 1;
            callsign = {16{8'h20}};
            callsign_length = corner ? 6 : 0;
            frequency_length = 0;
            @(posedge clk);
            @(negedge clk);
            reset = 0;
            left = corner ? 1114 : 340;
            top = corner ? 16 : 60;
            size = corner ? 150 : 600;
            dut.x = 0;
            dut.y = top + row - 1;
            address = dut.logo_rom[(corner ? 600 : 0) + row];
            run_left = 0;
            index = 0;
            for (cycle = 0; cycle < 3 * 1650 + 10; cycle = cycle + 1) begin
                @(posedge clk);
                #1;
                if (cycle >= 1650 + 10) begin
                    expected_x = (cycle - 1650 - 10) % 1650;
                    expected_y = top + row + (cycle - 1650 - 10) / 1650;
                    expected_active = expected_x < 1280 && expected_y < 720;
                    expected_rgb = 0;
                    if (expected_x == 0 && expected_y < top + size) begin
                        address = dut.logo_rom[(corner ? 600 : 0) + expected_y - top];
                        run_left = 0;
                    end
                    if (expected_active &&
                        expected_x >= left && expected_x < left + size &&
                        expected_y >= top && expected_y < top + size) begin
                        if (run_left == 0) begin
                            run_left = dut.logo_rom[address] >> 6;
                            index = dut.logo_rom[address] & 63;
                            address = address + 1;
                        end
                        expected_rgb = dut.palette[index];
                        run_left = run_left - 1;
                    end
                    if (rgb !== expected_rgb || active !== expected_active ||
                        hsync !== (expected_x >= 1390 && expected_x < 1430) ||
                        vsync !== 0)
                        $fatal(1, "Pixel stream (%0d,%0d), corner=%0d: RGB=%h expected=%h active=%b expected=%b",
                               expected_x, expected_y, corner, rgb, expected_rgb,
                               active, expected_active);
                end
            end
            if (run_left != 0)
                $fatal(1, "Final run exceeded row width");
        end
    endtask

    integer memory_index;
    integer pixel_cycle;
    reg [23:0] expected_text_pixels [0:219];
    initial begin
        dut.x = 12'd340;
        dut.y = 12'd60;
        #1;
        if (!dut.in_logo || dut.logo_size != 600 || dut.logo_relative_x != 0)
            $fatal(1, "Enlarged logo was not centered in the startup state");

        callsign_length = 6;
        frequency_length = 11;
        callsign[127 -: 8] = "A";
        #1;
        if (dut.font_scale != 16)
            $fatal(1, "A six-character callsign did not use 200%% font scale");

        dut.x = 12'd368;
        dut.y = 12'd304;
        #1;
        if (!dut.in_text)
            $fatal(1, "A glyph's lit pixel was not rendered");

        dut.x = 12'd352;
        #1;
        if (dut.in_text)
            $fatal(1, "A glyph's unlit pixel was rendered");

        callsign[127 - 5 * 8 -: 8] = "A";
        @(negedge clk);
        dut.x = 12'd848;
        dut.y = 12'd304;
        repeat (11) @(posedge clk);
        #1;
        if (rgb !== 24'hffffff)
            $fatal(1, "Last callsign character was not rendered");
        callsign[127 - 8 -: 8] = "A";
        callsign_colors[127 -: 16] = 16'he01c;
        @(negedge clk);
        dut.x = 12'd368;
        dut.y = 12'd304;
        repeat (11) @(posedge clk);
        #1;
        if (rgb !== 24'hff0000)
            $fatal(1, "First callsign character was not red");
        @(negedge clk);
        dut.x = 12'd464;
        repeat (11) @(posedge clk);
        #1;
        if (rgb !== 24'h00ff00)
            $fatal(1, "Second callsign character was not green");
        @(negedge clk);
        dut.x = 12'd352;
        dut.y = 12'd304;
        for (pixel_cycle = 0; pixel_cycle < 220; pixel_cycle = pixel_cycle + 1) begin
            #1;
            expected_text_pixels[pixel_cycle] = dut.in_text
                ? (dut.character_index == 0 ? 24'hff0000 : 24'h00ff00)
                : 24'h202020;
            @(posedge clk);
            #1;
            if (pixel_cycle >= 10 &&
                rgb !== expected_text_pixels[pixel_cycle - 10])
                $fatal(1, "Callsign color pipeline mismatch at pixel %0d: %h expected %h",
                       pixel_cycle, rgb, expected_text_pixels[pixel_cycle - 10]);
            @(negedge clk);
        end
        callsign_colors[127 -: 8] = 8'ha5;
        @(negedge clk);
        dut.x = 12'd368;
        repeat (11) @(posedge clk);
        #1;
        if (rgb !== 24'hb62455)
            $fatal(1, "RGB332 color expansion was incorrect: %h", rgb);
        callsign_colors = {16{8'hff}};
        @(negedge clk);
        dut.x = 12'd944;
        repeat (11) @(posedge clk);
        #1;
        if (rgb !== 24'h000000)
            $fatal(1, "Text extended past the callsign");

        dut.x = 12'd336;
        dut.y = 12'd360;
        #1;
        if (!dut.box_border)
            $fatal(1, "Gray frame border was not rendered");

        dut.x = 12'd346;
        #1;
        if (!dut.in_rounded_box || dut.box_border)
            $fatal(1, "Dark box interior was not rendered");

        dut.x = 12'd336;
        dut.y = 12'd280;
        #1;
        if (dut.in_rounded_box)
            $fatal(1, "Top-left rounded corner was not clipped");

        frequency = 128'h3134342E333030204D687A0000000000;
        @(negedge clk);
        dut.x = 12'd392;
        dut.y = 12'd467;
        #1;
        if (dut.in_frequency_area)
            $fatal(1, "Frequency entered the 28-pixel gap below the frame");
        dut.y = 12'd468;
        #1;
        if (!dut.in_frequency || dut.frequency_pixel_size != 8 ||
            dut.frequency_top != 468 || dut.frequency_text_height != 56)
            $fatal(1, "Frequency was not positioned at half the callsign scale");
        @(posedge clk);
        #1;
        if (dut.frequency_stage)
            $fatal(1, "Frequency pixel bypassed its glyph pipeline stage");
        @(posedge clk);
        #1;
        if (dut.frequency_stage)
            $fatal(1, "Frequency glyph lookup completed before its character stage");
        @(posedge clk);
        #1;
        @(posedge clk);
        #1;
        @(posedge clk);
        #1;
        if (!dut.frequency_stage)
            $fatal(1, "Frequency pixel was not latched for display");
        @(posedge clk);
        #1;
        @(posedge clk);
        #1;
        @(posedge clk);
        #1;
        @(posedge clk);
        #1;
        @(posedge clk);
        #1;
        @(posedge clk);
        #1;
        if (rgb !== 24'h4080ff || !active || hsync || vsync)
            $fatal(1, "Frequency RGB was not aligned with active video and sync");

        @(negedge clk);
        dut.x = 12'd392;
        frequency_color = 24'h12a556;
        repeat (11) @(posedge clk);
        #1;
        if (rgb !== 24'h12a556)
            $fatal(1, "Custom frequency color was not displayed");
        @(negedge clk);
        dut.x = 12'd448;
        repeat (11) @(posedge clk);
        #1;
        if (rgb !== 24'h12a556)
            $fatal(1, "Frequency characters did not share one color");
        @(negedge clk);
        force dut.x = 12'd448;
        repeat (11) @(posedge clk);
        @(negedge clk);
        frequency_color = 24'hff0000;
        repeat (10) @(posedge clk);
        #1;
        if (rgb !== 24'h12a556)
            $fatal(1, "Frequency color changed before the pixel pipeline");
        @(posedge clk);
        #1;
        if (rgb !== 24'hff0000)
            $fatal(1, "Frequency color was not aligned with the pixel pipeline");
        release dut.x;
        frequency_color = 24'h4080ff;

        callsign_length = 16;
        #1;
        if (dut.font_scale != 8 || dut.box_width > 1280 ||
            dut.frequency_pixel_size != 4)
            $fatal(1, "A long callsign was not scaled to fit the display");

        callsign[7:0] = "A";
        callsign_colors[7:0] = 8'h03;
        @(negedge clk);
        dut.x = 12'd984;
        dut.y = 12'd332;
        repeat (11) @(posedge clk);
        #1;
        if (rgb !== 24'h0000ff)
            $fatal(1, "Last character of a long callsign was not blue");
        callsign_colors = {16{8'hff}};

        dut.x = 12'd516;
        dut.y = 12'd453;
        #1;
        if (dut.in_frequency_area)
            $fatal(1, "Frequency entered the 14-pixel gap below the frame");
        dut.y = 12'd454;
        #1;
        if (!dut.in_frequency || dut.frequency_top != 454 ||
            dut.frequency_text_height != 28)
            $fatal(1, "Small frequency was not positioned half a font height below the frame");

        dut.x = 12'd1114;
        dut.y = 12'd16;
        #1;
        if (!dut.in_logo || dut.logo_size != 150 || dut.logo_relative_x != 0)
            $fatal(1, "Logo was not placed at the top-right");
        dut.x = 12'd1263;
        dut.y = 12'd165;
        #1;
        if (!dut.in_logo || dut.logo_relative_x != 149 || dut.logo_relative_y != 149)
            $fatal(1, "Corner logo did not include its final source pixel");

        callsign_length = 0;
        frequency_length = 0;
        dut.x = 12'd340;
        dut.y = 12'd60;
        #1;
        if (!dut.in_logo || dut.logo_size != 600 || dut.logo_relative_x != 0)
            $fatal(1, "Enlarged logo was not centered when entries were cleared");

        dut.x = 12'd342;
        dut.y = 12'd62;
        #1;
        if (!dut.in_logo || dut.logo_relative_x != 2 || dut.logo_relative_y != 2)
            $fatal(1, "Center logo did not map to native source pixels");

        dut.x = 12'd343;
        dut.y = 12'd63;
        #1;
        if (!dut.in_logo || dut.logo_relative_x != 3 || dut.logo_relative_y != 3)
            $fatal(1, "Center logo did not preserve adjacent native pixels");

        dut.x = 12'd939;
        dut.y = 12'd659;
        #1;
        if (!dut.in_logo || dut.logo_relative_x != 599 || dut.logo_relative_y != 599)
            $fatal(1, "Centered logo did not preserve the source image dimensions");

        dut.x = 12'd940;
        #1;
        if (dut.in_logo)
            $fatal(1, "Centered logo exceeded its 600-pixel width");

        @(negedge clk);
        dut.x = 12'd339;
        dut.y = 12'd60;
        #1;
        if (dut.in_logo)
            $fatal(1, "Centered logo exceeded its left boundary");

        @(negedge clk);
        dut.x = 12'd1300;
        dut.y = 12'd100;
        repeat (11) @(posedge clk);
        #1;
        if (active)
            $fatal(1, "Active output did not clear after the display boundary");
        @(negedge clk);
        dut.x = 12'd1390;
        dut.y = 12'd100;
        repeat (10) @(posedge clk);
        #1;
        if (active)
            $fatal(1, "Active output arrived before the render pipeline completed");
        @(posedge clk);
        #1;
        if (!hsync || active)
            $fatal(1, "Horizontal sync was not aligned with its sampled blanking pixel");
        @(negedge clk);
        dut.x = 12'd1279;
        repeat (11) @(posedge clk);
        #1;
        if (hsync || !active)
            $fatal(1, "Active video was not aligned with its sampled display pixel");
        @(negedge clk);
        dut.x = 12'd1430;
        repeat (11) @(posedge clk);
        #1;
        if (hsync || active)
            $fatal(1, "Sync/active outputs did not track the delayed pixel boundary");
        @(negedge clk);
        dut.x = 12'd1300;
        dut.y = 12'd725;
        repeat (11) @(posedge clk);
        #1;
        if (!vsync || active)
            $fatal(1, "Vertical sync was not aligned with its sampled blanking pixel");

        check_logo_line(0, 0);
        check_logo_line(1, 0);
        check_logo_line(299, 0);
        check_logo_line(599, 0);
        check_logo_line(0, 1);
        check_logo_line(149, 1);

        // A mode change mid-line must not display a buffer from the old image.
        @(negedge clk);
        reset = 1;
        callsign_length = 0;
        @(posedge clk);
        @(negedge clk);
        reset = 0;
        dut.x = 0;
        dut.y = 59;
        while (dut.y != 60 || dut.x != 500) @(negedge clk);
        callsign_length = 6;
        #1;
        if (dut.line_valid)
            $fatal(1, "Old center line remained valid after a mode change");
        while (dut.y != 61 || dut.x != 1100) @(negedge clk);
        if (dut.line_valid)
            $fatal(1, "Old-mode prefetched line was displayed");
        while (dut.y != 62 || dut.x != 1100) @(negedge clk);
        if (!dut.line_valid)
            $fatal(1, "Corner rendering did not recover after mode change");

        // Alternating single-pixel runs exercise the shortest possible run.
        // The row still fits within the 1650-cycle decode budget.
        for (memory_index = 0; memory_index < 64; memory_index = memory_index + 1)
            dut.palette[memory_index] = 24'h010101 * memory_index;
        dut.logo_rom[599] = dut.LOGO_ROM_WORDS - 600;
        for (memory_index = 0; memory_index < 600; memory_index = memory_index + 1)
            dut.logo_rom[dut.LOGO_ROM_WORDS - 600 + memory_index] =
                16'd64 + (memory_index % 63 + 1);
        check_logo_line(599, 0);

        $display("PASS: callsign rendering, rounded frame, logo sampling, and pipeline alignment");
        $finish;
    end
endmodule

`default_nettype wire
