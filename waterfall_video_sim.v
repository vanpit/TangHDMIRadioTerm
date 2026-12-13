`timescale 1ns/1ps
`default_nettype none

module waterfall_video_sim;
    reg clk = 0, reset = 1, config_toggle = 0, memory_ack = 0, mode = 1;
    wire config_ack, active, hsync, vsync;
    wire [23:0] rgb;
    wire [10:0] read_address;
    wire display_bank;
    wire [7:0] intensity;
    reg write_enable = 0, write_bank = 0;
    reg [8:0] write_address = 0;
    reg [31:0] write_data = 0;
    integer bank, word_index, n, pixel_x;
    reg [11:0] test_y;
    always #5 clk = ~clk;
    waterfall_line_buffer line_buffer (
        .write_clk(clk), .write_enable(write_enable), .write_bank(write_bank),
        .write_address(write_address), .write_data(write_data),
        .read_clk(clk), .read_bank(display_bank), .read_address(read_address),
        .read_data(intensity)
    );
    video #(.WATERFALL_ENABLE(1)) dut (
        .clk(clk), .reset(reset),
        .sdram_testing(1'b0), .sdram_passed(1'b0), .sdram_failed(1'b0),
        .h_active(12'd1280), .h_total(12'd1650),
        .h_sync_start(12'd1390), .h_sync_end(12'd1430), .h_sync_positive(1'b1),
        .v_active(12'd720), .v_total(12'd750),
        .v_sync_start(12'd725), .v_sync_end(12'd730), .v_sync_positive(1'b1),
        .callsign(128'b0), .callsign_length(5'd0), .callsign_colors(128'b0),
        .frequency(128'b0), .frequency_length(5'd0), .frequency_color(24'b0),
        .alert(128'b0), .alert_length(5'd0), .alert_color(24'b0), .alert_phase(1'b1),
        .main_config_toggle(1'b0), .packet_ready_toggle(1'b0),
        .spectrum_config_toggle(1'b0), .spectrum_enable(1'b0),
        .passband_enable(1'b0), .passband_left(10'b0), .passband_right(10'b0),
        .notch_enable(1'b0), .notch_position(10'b0), .notch_left(10'b0), .notch_right(10'b0),
        .contour_enable(1'b0), .contour_position(10'b0), .contour_width(10'b0),
        .width_text(128'b0), .width_length(5'b0), .shift_text(128'b0), .shift_length(5'b0),
        .notch_text(128'b0), .notch_text_length(5'b0),
        .contour_text(128'b0), .contour_text_length(5'b0),
        .spectrum_amplitude(8'b0), .spectrum_fresh_frame(1'b0),
        .waterfall_config_toggle(config_toggle), .waterfall_memory_ack(memory_ack),
        .waterfall_config_ack(config_ack), .waterfall_mode(mode), .waterfall_flags(4'hf),
        .waterfall_shade(8'd128), .waterfall_center(32'd32768),
        .waterfall_left(32'd32768), .waterfall_right(32'd65536),
        .waterfall_label0("100             "), .waterfall_label1("200             "),
        .waterfall_label2("300             "), .waterfall_length0(5'd3),
        .waterfall_length1(5'd3), .waterfall_length2(5'd3),
        .waterfall_memory_online(1'b1), .waterfall_read_ack(1'b0),
        .waterfall_read_has_data(1'b0), .waterfall_read_address(read_address),
        .waterfall_display_bank(display_bank), .waterfall_intensity(intensity),
        .hsync(hsync), .vsync(vsync), .active(active), .rgb(rgb)
    );

    function [7:0] sample;
        input integer column, selected_bank;
        begin
            sample = (column * 37 + (column >> 2) * 13 +
                      (column >> 5) * 17 + selected_bank * 19) & 63;
        end
    endfunction

    function [23:0] expected_color;
        input integer column, selected_bank;
        reg [7:0] value;
        begin
            value = sample(column, selected_bank);
            expected_color = {8'd0, value >> 1, 8'd16 + value};
        end
    endfunction

    task sample_pixel;
        input [11:0] px;
        input [11:0] py;
        input [23:0] expected;
        begin
            @(negedge clk);
            dut.timing.y = py;
            dut.timing.x = 0;
            while (dut.timing.x != px) @(posedge clk);
            repeat (10) @(posedge clk);
            #1;
            if (rgb !== expected || !active || hsync || vsync)
                $fatal(1, "Pixel (%0d,%0d) rgb=%h expected=%h", px, py, rgb, expected);
        end
    endtask

    initial begin
        repeat (5) @(negedge clk); reset = 0;
        force dut.normal_mode_sync = 1;
        force dut.vblank = 0;
        config_toggle = 1; memory_ack = 1;
        repeat (15) @(negedge clk);
        if (dut.waterfall_mode_pixel || config_ack)
            $fatal(1, "Mode changed outside VBlank");
        force dut.vblank = 1;
        repeat (60) @(negedge clk);
        if (!dut.waterfall_mode_pixel || !config_ack)
            $fatal(1, "Waterfall mode not committed");
        if (dut.rf_scale_x0 != 64 || dut.rf_scale_x1 != 622 || dut.rf_scale_x2 != 1180)
            $fatal(1, "RF scale labels not aligned");
        force dut.vblank = 0;
        force dut.waterfall.display_valid = 1;
        for (bank = 0; bank < 2; bank = bank + 1)
            for (word_index = 0; word_index < 288; word_index = word_index + 1) begin
                @(negedge clk);
                write_enable = 1; write_bank = bank; write_address = word_index;
                write_data = {sample(word_index*4+3, bank), sample(word_index*4+2, bank),
                              sample(word_index*4+1, bank), sample(word_index*4, bank)};
            end
        @(negedge clk); write_enable = 0;
        force dut.waterfall_intensity = 0;
        sample_pixel(637, 600, 24'h000010);
        sample_pixel(638, 600, 24'hffffff);
        sample_pixel(639, 600, 24'hffffff);
        sample_pixel(640, 600, 24'hffffff);
        sample_pixel(1214, 600, 24'hff9000);
        sample_pixel(1215, 600, 24'hff9000);
        sample_pixel(69, 656, 24'h7fafc8);
        sample_pixel(64, 684, 24'h000000);
        release dut.waterfall_intensity;
        force dut.waterfall.center_visible = 0;
        force dut.waterfall.left_visible = 0;
        force dut.waterfall.right_visible = 0;
        force dut.waterfall.shade_visible = 0;
        for (bank = 0; bank < 2; bank = bank + 1) begin
            if (bank == 0) force dut.waterfall.display_bank = 0;
            else force dut.waterfall.display_bank = 1;
            @(negedge clk); dut.timing.y = 600; dut.timing.x = 0;
            for (n = 0; n < 1230; n = n + 1) begin
                @(posedge clk); pixel_x = dut.timing.x - 10;
                #1;
                if (pixel_x >= 64 && pixel_x < 1216 &&
                    (rgb !== expected_color(pixel_x - 64, bank) ||
                     active !== 1 || hsync !== 0 || vsync !== 0))
                    $fatal(1, "Bank %0d pixel %0d: rgb=%h expected=%h",
                           bank, pixel_x - 64, rgb, expected_color(pixel_x - 64, bank));
            end
        end
        force dut.waterfall.display_valid = 0;
        sample_pixel(70, 600, 24'h000010);
        force dut.waterfall.display_valid = 1;
        sample_pixel(70, 600, expected_color(6, 1));
        release dut.waterfall.display_bank;
        release dut.waterfall.center_visible;
        release dut.waterfall.left_visible;
        release dut.waterfall.right_visible;
        release dut.waterfall.shade_visible;
        mode = 0; config_toggle = 0; memory_ack = 0;
        repeat (15) @(negedge clk);
        if (!dut.waterfall_mode_pixel) $fatal(1, "Mode changed during active frame");
        force dut.vblank = 1;
        repeat (60) @(negedge clk);
        if (dut.waterfall_mode_pixel || config_ack)
            $fatal(1, "Audio mode not committed");
        $display("PASS: atomic video mode and waterfall pipeline alignment");
        $finish;
    end
endmodule
`default_nettype wire
