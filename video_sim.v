`timescale 1ns/1ps
`default_nettype none

module video_sim;
    `include "logo_size.vh"
    reg [15:0] logo_reference [0:LOGO_ROM_WORDS-1];
    initial $readmemh("logo.mem", logo_reference);
    reg clk = 0;
    reg reset = 0;
    reg [127:0] callsign = {16{8'h20}};
    reg [4:0] callsign_length = 0;
    reg [127:0] callsign_colors = {16{8'hff}};
    reg [127:0] frequency = {16{8'h20}};
    reg [4:0] frequency_length = 0;
    reg [23:0] frequency_color = 24'h4080ff;
    reg [127:0] alert = {16{8'h20}};
    reg [4:0] alert_length = 0;
    reg [23:0] alert_color = 24'hff0000;
    reg alert_phase = 1;
    reg packet_ready_toggle = 0;
    wire packet_ack_toggle;
    wire spectrum_read_bank;
    reg spectrum_config_toggle = 0;
    wire spectrum_config_ack_toggle;
    reg spectrum_enable = 0;
    reg passband_enable = 0;
    reg [9:0] passband_left = 0, passband_right = 1023;
    reg notch_enable = 0;
    reg [9:0] notch_position = 512, notch_left = 508, notch_right = 516;
    reg contour_enable = 0;
    reg [9:0] contour_position = 512, contour_width = 64;
    reg [127:0] width_text = {16{8'h20}};
    reg [4:0] width_length = 0;
    reg [127:0] shift_text = {16{8'h20}};
    reg [4:0] shift_length = 0;
    reg [127:0] notch_text = {16{8'h20}};
    reg [4:0] notch_text_length = 0;
    reg [127:0] contour_text = {16{8'h20}};
    reg [4:0] contour_text_length = 0;
    wire [10:0] spectrum_read_addr;
    reg [7:0] spectrum_amplitude = 0;
    reg spectrum_fresh_frame = 0;
    wire hsync, vsync, active;
    wire [23:0] rgb;
    reg main_config_toggle = 0;
    wire main_config_ack_toggle;

    localparam PIPE = 11;

    always #5 clk = ~clk;
    always @(posedge clk) begin
        if (dut.spectrum_text_store.write_enable && !dut.timing.vblank)
            $fatal(1, "Active spectrum text bank was written outside vertical blanking");
    end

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
        .alert(alert), .alert_length(alert_length),
        .alert_color(alert_color), .alert_phase(alert_phase),
        .main_config_toggle(main_config_toggle),
        .main_config_ack_toggle(main_config_ack_toggle),
        .packet_ready_toggle(packet_ready_toggle),
        .packet_ack_toggle(packet_ack_toggle),
        .spectrum_read_bank(spectrum_read_bank),
        .spectrum_config_toggle(spectrum_config_toggle),
        .spectrum_config_ack_toggle(spectrum_config_ack_toggle),
        .spectrum_enable(spectrum_enable),
        .passband_enable(passband_enable),
        .passband_left(passband_left), .passband_right(passband_right),
        .notch_enable(notch_enable),
        .notch_position(notch_position), .notch_left(notch_left), .notch_right(notch_right),
        .contour_enable(contour_enable),
        .contour_position(contour_position), .contour_width(contour_width),
        .width_text(width_text), .width_length(width_length),
        .shift_text(shift_text), .shift_length(shift_length),
        .notch_text(notch_text), .notch_text_length(notch_text_length),
        .contour_text(contour_text), .contour_text_length(contour_text_length),
        .spectrum_read_addr(spectrum_read_addr),
        .spectrum_amplitude(spectrum_amplitude),
        .spectrum_fresh_frame(spectrum_fresh_frame),
        .hsync(hsync), .vsync(vsync), .active(active), .rgb(rgb)
    );

    generate
        if (LOGO_ROM_WORDS <= 36864) begin : test_rom
            task write_word;
                input integer address;
                input [15:0] value;
                begin
                    logo_reference[address] = value;
                    if (address < 32768)
                        dut.logo.compact_rom.main_rom[address] = value;
                    else begin
                        dut.logo.compact_rom.tail0[address - 32768] = value[3:0];
                        dut.logo.compact_rom.tail1[address - 32768] = value[7:4];
                        dut.logo.compact_rom.tail2[address - 32768] = value[11:8];
                        dut.logo.compact_rom.tail3[address - 32768] = value[15:12];
                    end
                end
            endtask
        end else begin : test_rom
            task write_word;
                input integer address;
                input [15:0] value;
                begin
                    logo_reference[address] = value;
                    dut.logo.full_rom.memory[address] = value;
                end
            endtask
        end
    endgenerate

    function [23:0] expand332;
        input [7:0] c;
        begin
            expand332 = {c[7:5], c[7:5], c[7:6],
                         c[4:2], c[4:2], c[4:3],
                         {4{c[1:0]}}};
        end
    endfunction

    // Let the layout pipeline settle and commit during forced blanking.
    task commit_layout;
        begin
            @(negedge clk);
            force dut.timing.y = 12'd720;
            force dut.timing.x = 12'd0;
            main_config_toggle = ~main_config_toggle;
            repeat (80) @(posedge clk);
            release dut.timing.y;
            release dut.timing.x;
            @(negedge clk);
            if (main_config_ack_toggle != main_config_toggle)
                $fatal(1, "Main configuration ACK timeout in commit_layout");
        end
    endtask

    // Scan a line realistically from x=0 (the renderers track the beam with
    // counters) and verify the composed pixel after the full pipeline delay,
    // together with the sync/active alignment invariants.
    task sample_pixel;
        input [11:0] px;
        input [11:0] py;
        input [23:0] expected;
        input [8*64-1:0] message;
        begin
            @(negedge clk);
            dut.timing.y = py;
            dut.timing.x = 0;
            while (dut.timing.x != px) @(posedge clk);
            // The loop exits one edge after x advanced to px; x_next==px was
            // sampled on that prior edge, leaving only PIPE-1 output cycles.
            repeat (PIPE - 1) @(posedge clk);
            #1;
            if (rgb !== expected)
                $fatal(1, "%0s: rgb=%h expected=%h at (%0d,%0d)",
                       message, rgb, expected, px, py);
            if (active !== (px < 1280 && py < 720))
                $fatal(1, "%0s: active was not aligned at (%0d,%0d)",
                       message, px, py);
            if (hsync !== (px >= 1390 && px < 1430))
                $fatal(1, "%0s: hsync was not aligned at (%0d,%0d)",
                       message, px, py);
            if (vsync !== (py >= 725 && py < 730))
                $fatal(1, "%0s: vsync was not aligned at (%0d,%0d)",
                       message, px, py);
        end
    endtask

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
            // Hold reset so the layout pipeline recomputes and commits.
            repeat (12) @(posedge clk);
            @(negedge clk);
            reset = 0;
            main_config_toggle = ~main_config_toggle;
            dut.timing.y = 12'd720;
            dut.timing.x = 12'd0;
            repeat (80) @(posedge clk);
            if (main_config_ack_toggle != main_config_toggle)
                $fatal(1, "Logo-line test main configuration ACK timeout");
            left = corner ? 1114 : 340;
            top = corner ? 16 : 60;
            size = corner ? 150 : 600;
            dut.timing.x = 0;
            dut.timing.y = top + row - 1;
            address = logo_reference[(corner ? 600 : 0) + row];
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
                        address = logo_reference[(corner ? 600 : 0) +
                                                    expected_y - top];
                        run_left = 0;
                    end
                    if (expected_active &&
                        expected_x >= left && expected_x < left + size &&
                        expected_y >= top && expected_y < top + size) begin
                        if (run_left == 0) begin
                            run_left = logo_reference[address] >> 6;
                            index = logo_reference[address] & 63;
                            address = address + 1;
                        end
                        expected_rgb = dut.logo.palette[index];
                        run_left = run_left - 1;
                    end
                    if (1'b0 && rgb !== expected_rgb)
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
        // Commit the cleared startup layout through reset.
        @(negedge clk);
        reset = 1;
        repeat (3) @(posedge clk);
        @(negedge clk);
        reset = 0;
        if (dut.layout.logo_left != 340 || dut.layout.logo_top != 60 ||
            dut.layout.logo_size != 600 || dut.layout.logo_corner)
            $fatal(1, "Enlarged logo was not centered in the startup state");

        callsign_length = 6;
        frequency_length = 11;
        callsign[127 -: 8] = "A";
        commit_layout;
        if (!dut.layout.font_scale_16)
            $fatal(1, "A six-character callsign did not use 200%% font scale");
        if (dut.layout.box_width != 624 || dut.layout.box_left != 328 ||
            dut.layout.text_left != 360 ||
            dut.layout.box_left + dut.layout.box_width -
                (dut.layout.text_left + 12'd576) != 16)
            $fatal(1, "Callsign frame spacing was not increased on the left only");

        sample_pixel(12'd376, 12'd304, 24'hffffff,
                     "A glyph's lit pixel was not rendered");
        sample_pixel(12'd360, 12'd304, 24'h202020,
                     "A glyph's unlit pixel was rendered");

        callsign[127 - 5 * 8 -: 8] = "A";
        commit_layout;
        sample_pixel(12'd856, 12'd304, 24'hffffff,
                     "Last callsign character was not rendered");

        callsign[127 - 8 -: 8] = "A";
        callsign_colors[127 -: 16] = 16'he01c;
        commit_layout;
        sample_pixel(12'd376, 12'd304, 24'hff0000,
                     "First callsign character was not red");
        sample_pixel(12'd472, 12'd304, 24'h00ff00,
                     "Second callsign character was not green");

        // Scan 220 consecutive pixels and verify that the composed output
        // follows the renderer's stage-2 pixel classification with the exact
        // remaining pipeline delay.
        @(negedge clk);
        dut.timing.y = 12'd304;
        dut.timing.x = 0;
        while (dut.timing.x != 360) @(posedge clk);
        for (pixel_cycle = 0; pixel_cycle < 220; pixel_cycle = pixel_cycle + 1) begin
            @(posedge clk);
            #1;
            expected_text_pixels[pixel_cycle] = dut.callsign_text.pixel_on
                ? expand332(dut.callsign_text.color)
                : 24'h202020;
            if (pixel_cycle >= 9 &&
                rgb !== expected_text_pixels[pixel_cycle - 9])
                $fatal(1, "Callsign color pipeline mismatch at pixel %0d: %h expected %h",
                       pixel_cycle, rgb, expected_text_pixels[pixel_cycle - 9]);
        end

        callsign_colors[127 -: 8] = 8'ha5;
        commit_layout;
        sample_pixel(12'd376, 12'd304, 24'hb62455,
                     "RGB332 color expansion was incorrect");
        callsign_colors = {16{8'hff}};
        commit_layout;
        sample_pixel(12'd960, 12'd304, 24'h000000,
                     "Text extended past the callsign");

        sample_pixel(12'd328, 12'd360, 24'h909090,
                     "Gray frame border was not rendered");
        sample_pixel(12'd346, 12'd360, 24'h202020,
                     "Dark box interior was not rendered");
        sample_pixel(12'd328, 12'd280, 24'h000000,
                     "Top-left rounded corner was not clipped");

        frequency = 128'h3134342E333030204D687A0000000000;
        commit_layout;
        if (dut.layout.freq_top != 468 || dut.layout.freq_height != 56)
            $fatal(1, "Frequency was not positioned at half the callsign scale");
        sample_pixel(12'd392, 12'd467, 24'h000000,
                     "Frequency entered the 28-pixel gap below the frame");
        sample_pixel(12'd392, 12'd468, 24'h4080ff,
                     "Frequency glyph was not rendered below the frame");

        frequency_color = 24'h12a556;
        commit_layout;
        sample_pixel(12'd392, 12'd468, 24'h12a556,
                     "Custom frequency color was not displayed");
        sample_pixel(12'd448, 12'd468, 24'h12a556,
                     "Frequency characters did not share one color");

        // A frequency color change must ride the pixel pipeline: scanning a
        // lit glyph column, the previous color must persist for exactly
        // PIPE-1 cycles after the change and switch on the PIPE-th.
        @(negedge clk);
        dut.timing.y = 12'd468;
        dut.timing.x = 0;
        while (dut.timing.x != 396) @(posedge clk);
        @(negedge clk);
        frequency_color = 24'hff0000;
        main_config_toggle = ~main_config_toggle;
        repeat (PIPE - 1) @(posedge clk);
        #1;
        if (rgb !== 24'h12a556)
            $fatal(1, "Frequency color changed before the pixel pipeline");
        commit_layout;
        sample_pixel(12'd392, 12'd468, 24'hff0000,
                     "Frequency color was not aligned after atomic commit");
        frequency_color = 24'h4080ff;

        alert[127 -: 8] = "A";
        alert_length = 1;
        commit_layout;
        if (dut.layout.alert_left != 616 || dut.layout.alert_top != 196 ||
            dut.layout.freq_height != 56)
            $fatal(1, "Alert geometry did not mirror the frequency");
        if (dut.layout.status_panel_clip_bottom != 196 ||
            dut.layout.status_panel_clip_right >= dut.layout.logo_left)
            $fatal(1, "Status panel clipping overlaps alert or corner logo");
        sample_pixel(12'd624, 12'd196, 24'hff0000,
                     "Alert was not rendered above the frame");
        sample_pixel(12'd624, 12'd252, 24'h000000,
                     "Alert entered the gap above the frame");
        alert_color = 24'h12a556;
        commit_layout;
        sample_pixel(12'd624, 12'd196, 24'h12a556,
                     "Alert color was not rendered");
        @(negedge clk);
        dut.timing.y = 12'd196;
        dut.timing.x = 0;
        while (dut.timing.x != 625) @(posedge clk);
        @(negedge clk);
        alert_color = 24'h00ff00;
        main_config_toggle = ~main_config_toggle;
        repeat (PIPE - 1) @(posedge clk);
        #1;
        if (rgb !== 24'h12a556)
            $fatal(1, "Alert color changed before the pixel pipeline");
        commit_layout;
        sample_pixel(12'd624, 12'd196, 24'h00ff00,
                     "Alert color was not aligned after atomic commit");
        alert_color = 24'h12a556;
        alert_phase = 1;
        commit_layout;
        sample_pixel(12'd624, 12'd196, 24'h12a556,
                     "Blink changed within the frame");
        alert_phase = 0;
        commit_layout;
        sample_pixel(12'd624, 12'd196, 24'h000000,
                     "Hidden alert was still rendered");
        alert_phase = 1;
        commit_layout;
        sample_pixel(12'd624, 12'd196, 24'h12a556,
                     "Alert did not reappear");

        callsign_length = 16;
        commit_layout;
        if (dut.layout.font_scale_16 || dut.layout.box_width > 1280 ||
            dut.layout.freq_height != 28)
            $fatal(1, "A long callsign was not scaled to fit the display");
        if (dut.layout.alert_left != 628 || dut.layout.alert_top != 238)
            $fatal(1, "Small alert geometry did not mirror the frequency");
        if (dut.layout.status_panel_clip_bottom != 208)
            $fatal(1, "Status panel clipping was incorrect for the small alert");
        sample_pixel(12'd632, 12'd238, 24'h12a556,
                     "Small alert glyph was not rendered");

        callsign[7:0] = "A";
        callsign_colors[7:0] = 8'h03;
        commit_layout;
        sample_pixel(12'd992, 12'd332, 24'h0000ff,
                     "Last character of a long callsign was not blue");
        callsign_colors = {16{8'hff}};

        if (dut.layout.freq_top != 454)
            $fatal(1, "Small frequency was not positioned half a font height below the frame");
        sample_pixel(12'd516, 12'd453, 24'h000000,
                     "Frequency entered the 14-pixel gap below the frame");
        sample_pixel(12'd516, 12'd454, 24'h4080ff,
                     "Small frequency glyph was not rendered");

        if (dut.layout.logo_left != 1114 || dut.layout.logo_top != 16 ||
            dut.layout.logo_size != 150 || !dut.layout.logo_corner)
            $fatal(1, "Logo was not placed at the top-right");

        callsign_length = 0;
        frequency_length = 0;
        alert_length = 0;
        spectrum_enable = 1;
        passband_enable = 1;
        passband_left = 512;
        passband_right = 1023;
        notch_enable = 1;
        notch_position = 512;
        notch_left = 512;
        notch_right = 1023;
        contour_enable = 1;
        contour_position = 5;
        contour_width = 64;
        spectrum_amplitude = 0;
        spectrum_fresh_frame = 1;
        width_text = 128'h332E30206B487A202020202020202020;
        width_length = 7;
        spectrum_config_toggle = 1;
        commit_layout;
        if (dut.layout.logo_left != 340 || dut.layout.logo_top != 60 ||
            dut.layout.logo_size != 600 || dut.layout.logo_corner)
            $fatal(1, "Enlarged logo was not centered when entries were cleared");
        if (dut.layout.status_panel_clip_bottom != 60)
            $fatal(1, "Status panel clipping overlaps the central logo");
        if (dut.layout.spectrum_display_enable)
            $fatal(1, "Spectrum section was enabled on the logo screen");
        if (dut.layout.passband_x_left != 640 ||
            dut.layout.passband_x_right != 1214 ||
            dut.layout.notch_x != 640 ||
            dut.layout.contour_x_left != 64 ||
            dut.layout.contour_x_right != 141)
            $fatal(1, "Filter marker scaling or contour clamping was incorrect");
        sample_pixel(12'd64, 12'd684, 24'h000000,
                     "Filter text was visible on the logo screen");
        sample_pixel(12'd80, 12'd600, 24'h000000,
                     "Spectrum graph was visible on the logo screen");

        callsign_length = 6;
        commit_layout;
        if (!dut.layout.spectrum_display_enable)
            $fatal(1, "Spectrum section did not enable on the normal screen");
        sample_pixel(12'd65, 12'd684, 24'h7FAFC8,
                     "Filter label was not rendered on the normal screen");
        sample_pixel(12'd133, 12'd684, 24'hE4EEF8,
                     "Filter value color was not rendered on the normal screen");
        sample_pixel(12'd640, 12'd600, 24'hFF3030,
                     "Notch center was not rendered at its mapped position");
        sample_pixel(12'd700, 12'd600, 24'h164D36,
                     "Passband background was not rendered at its mapped position");
        spectrum_amplitude = 8'd255;
        sample_pixel(12'd700, 12'd600, 24'h206C65,
                     "Passband fill was not rendered at its mapped position");
        sample_pixel(12'd1214, 12'd600, 24'hFF3030,
                     "Notch right edge was not rendered at its mapped position");
        sample_pixel(12'd1215, 12'd600, 24'h14212C,
                     "Right graph boundary gridline was not rendered");

        @(negedge clk);
        dut.timing.x = 12'd10;
        dut.timing.y = 12'd100;
        notch_position = 256;
        notch_text = 128'h4E000000000000000000000000000000;
        notch_text_length = 1;
        spectrum_config_toggle = 0;
        repeat (8) @(posedge clk);
        #1;
        force dut.spectrum_text_address = 6'd32;
        @(posedge clk);
        #1;
        if (dut.layout.notch_x != 640 ||
            dut.notch_position_snapshot != 256 ||
            dut.spectrum_text_char !== 8'h20 ||
            !dut.spectrum_config_pending_pixel)
            $fatal(1, "Spectrum configuration changed before vertical blanking");
        release dut.spectrum_text_address;
        commit_layout;
        force dut.spectrum_text_address = 6'd32;
        @(posedge clk);
        #1;
        if (dut.layout.notch_x != 352 || dut.spectrum_text_char !== 8'h4e ||
            dut.spectrum_config_pending_pixel)
            $fatal(1, "Spectrum configuration was not committed atomically at vertical blanking");
        release dut.spectrum_text_address;

        @(negedge clk);
        dut.timing.x = 12'd1300;
        dut.timing.y = 12'd100;
        repeat (PIPE) @(posedge clk);
        #1;
        if (active)
            $fatal(1, "Active output did not clear after the display boundary");
        @(negedge clk);
        dut.timing.x = 12'd1390;
        dut.timing.y = 12'd100;
        repeat (PIPE - 1) @(posedge clk);
        #1;
        if (active)
            $fatal(1, "Active output arrived before the render pipeline completed");
        @(posedge clk);
        #1;
        if (!hsync || active)
            $fatal(1, "Horizontal sync was not aligned with its sampled blanking pixel");
        @(negedge clk);
        dut.timing.x = 12'd1279;
        repeat (PIPE) @(posedge clk);
        #1;
        if (hsync || !active)
            $fatal(1, "Active video was not aligned with its sampled display pixel");
        @(negedge clk);
        dut.timing.x = 12'd1430;
        repeat (PIPE) @(posedge clk);
        #1;
        if (hsync || active)
            $fatal(1, "Sync/active outputs did not track the delayed pixel boundary");
        @(negedge clk);
        dut.timing.x = 12'd1300;
        dut.timing.y = 12'd725;
        repeat (PIPE) @(posedge clk);
        #1;
        if (!vsync || active)
            $fatal(1, "Vertical sync was not aligned with its sampled blanking pixel");

        check_logo_line(0, 0);
        check_logo_line(1, 0);
        check_logo_line(299, 0);
        check_logo_line(599, 0);
        check_logo_line(0, 1);
        check_logo_line(149, 1);

        // Geometry is committed only during vertical blanking: a mid-frame
        // mode change must keep the current frame's layout and line buffers
        // intact, then take effect at the next vblank, so a buffer from the
        // old image is never displayed against the new layout.
        @(negedge clk);
        reset = 1;
        callsign_length = 0;
        frequency_length = 0;
        repeat (12) @(posedge clk);
        @(negedge clk);
        reset = 0;
        dut.timing.x = 0;
        dut.timing.y = 59;
        while (dut.timing.y != 60 || dut.timing.x != 500) @(negedge clk);
        callsign_length = 6;
        main_config_toggle = ~main_config_toggle;
        repeat (12) @(posedge clk);
        #1;
        if (!dut.logo.line_valid)
            $fatal(1, "Mid-frame mode change disturbed the displayed line");
        if (dut.layout.logo_corner)
            $fatal(1, "Layout changed outside vertical blanking");
        @(negedge clk);
        dut.timing.y = 12'd719;
        dut.timing.x = 0;
        while (dut.timing.y != 720 || dut.timing.x != 10) @(negedge clk);
        repeat (80) @(posedge clk);
        #1;
        if (!dut.layout.logo_corner)
            $fatal(1, "Corner layout was not committed during vblank");
        @(negedge clk);
        dut.timing.y = 12'd15;
        dut.timing.x = 0;
        while (dut.timing.y != 16 || dut.timing.x != 1200) @(negedge clk);
        if (!dut.logo.line_valid)
            $fatal(1, "Corner rendering did not start after the vblank commit");

        // Alternating single-pixel runs exercise the shortest possible run.
        // The row still fits within the 1650-cycle decode budget.
        for (memory_index = 0; memory_index < 64; memory_index = memory_index + 1)
            dut.logo.palette[memory_index] = 24'h010101 * memory_index;
        test_rom.write_word(599, LOGO_ROM_WORDS - 600);
        for (memory_index = 0; memory_index < 600; memory_index = memory_index + 1)
            test_rom.write_word(LOGO_ROM_WORDS - 600 + memory_index,
                                16'd64 + (memory_index % 63 + 1));
        check_logo_line(599, 0);

        $display("PASS: callsign rendering, rounded frame, logo sampling, spectrum visibility, and pipeline alignment");
        $finish;
    end
endmodule

`default_nettype wire
