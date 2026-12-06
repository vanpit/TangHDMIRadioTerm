`timescale 1ns/1ps
`default_nettype none

module spectrum_config_sim;
    reg clk = 0;
    always #5 clk = ~clk;

    reg reset = 1;
    reg [11:0] forced_x = 0;
    reg [11:0] forced_y = 0;
    reg spectrum_config_toggle = 0;
    wire spectrum_config_ack_toggle;
    reg spectrum_enable = 1;
    reg passband_enable = 1;
    reg [9:0] passband_left = 100;
    reg [9:0] passband_right = 900;
    reg notch_enable = 1;
    reg [9:0] notch_position = 256;
    reg [9:0] notch_left = 250;
    reg [9:0] notch_right = 262;
    reg contour_enable = 1;
    reg [9:0] contour_position = 700;
    reg [9:0] contour_width = 48;
    reg [127:0] width_text = 0;
    reg [4:0] width_length = 16;
    reg [127:0] shift_text = 0;
    reg [4:0] shift_length = 16;
    reg [127:0] notch_text = 0;
    reg [4:0] notch_text_length = 16;
    reg [127:0] contour_text = 0;
    reg [4:0] contour_text_length = 16;

    wire hsync, vsync, active;
    wire [23:0] rgb;
    wire [0:0] spectrum_read_bank;
    wire [10:0] spectrum_read_addr;

    video #(.PIPELINE_DELAY(11)) dut (
        .clk(clk), .reset(reset),
        .h_active(12'd1280), .h_total(12'd1320),
        .h_sync_start(12'd1280), .h_sync_end(12'd1290),
        .h_sync_positive(1'b1),
        .v_active(12'd720), .v_total(12'd725),
        .v_sync_start(12'd720), .v_sync_end(12'd721),
        .v_sync_positive(1'b1),
        .callsign(128'd0), .callsign_length(5'd6),
        .callsign_colors(128'd0),
        .frequency(128'd0), .frequency_length(5'd0),
        .frequency_color(24'd0),
        .alert(128'd0), .alert_length(5'd0),
        .alert_color(24'd0), .alert_phase(1'b0),
        .main_config_toggle(1'b0),
        .main_config_ack_toggle(),
        .packet_ready_toggle(1'b0), .packet_ack_toggle(),
        .spectrum_read_bank(spectrum_read_bank),
        .spectrum_config_toggle(spectrum_config_toggle),
        .spectrum_config_ack_toggle(spectrum_config_ack_toggle),
        .spectrum_enable(spectrum_enable),
        .passband_enable(passband_enable),
        .passband_left(passband_left), .passband_right(passband_right),
        .notch_enable(notch_enable), .notch_position(notch_position),
        .notch_left(notch_left), .notch_right(notch_right),
        .contour_enable(contour_enable), .contour_position(contour_position),
        .contour_width(contour_width),
        .width_text(width_text), .width_length(width_length),
        .shift_text(shift_text), .shift_length(shift_length),
        .notch_text(notch_text), .notch_text_length(notch_text_length),
        .contour_text(contour_text), .contour_text_length(contour_text_length),
        .spectrum_read_addr(spectrum_read_addr),
        .spectrum_amplitude(8'd0), .spectrum_fresh_frame(1'b0),
        .hsync(hsync), .vsync(vsync), .active(active), .rgb(rgb)
    );

    initial begin
        force dut.timing.x = forced_x;
        force dut.timing.y = forced_y;
    end

    always @(posedge clk) begin
        if (!reset && !dut.timing.vblank &&
            dut.spectrum_text_store.write_enable)
            $fatal(1, "Text bank was written outside vertical blanking");
    end

    function [11:0] expected_notch_x;
        input [9:0] position;
        reg [13:0] scaled_position;
        begin
            scaled_position = position * 14'd9;
            expected_notch_x = 12'd64 + (scaled_position >> 3);
        end
    endfunction

    task set_texts;
        input [7:0] tag;
        begin
            width_text = {tag, {14{8'h20}}, tag + 8'd1};
            shift_text = {tag + 8'd2, {14{8'h20}}, tag + 8'd3};
            notch_text = {tag + 8'd4, {14{8'h20}}, tag + 8'd5};
            contour_text = {tag + 8'd6, {14{8'h20}}, tag + 8'd7};
        end
    endtask

    task tick;
        begin
            @(posedge clk);
            #1;
        end
    endtask

    task check_text_byte;
        input [5:0] address;
        input [7:0] expected;
        begin
            force dut.spectrum_text_address = address;
            @(posedge clk);
            #1;
            if (dut.spectrum_text_char !== expected)
                $fatal(1, "Text address %0d returned %02x, expected %02x",
                       address, dut.spectrum_text_char, expected);
            release dut.spectrum_text_address;
        end
    endtask

    task check_committed_snapshot;
        input [9:0] expected_position;
        input [7:0] expected_tag;
        begin
            if (dut.notch_position_snapshot !== expected_position)
                $fatal(1, "Geometry snapshot %0d did not commit",
                       dut.notch_position_snapshot);
            if (dut.layout.notch_x !== expected_notch_x(expected_position))
                $fatal(1, "Committed notch geometry %0d does not match position %0d (expected %0d)",
                       dut.layout.notch_x, expected_position,
                       expected_notch_x(expected_position));
            check_text_byte(6'd0, expected_tag);
            check_text_byte(6'd15, expected_tag + 8'd1);
            check_text_byte(6'd16, expected_tag + 8'd2);
            check_text_byte(6'd31, expected_tag + 8'd3);
            check_text_byte(6'd32, expected_tag + 8'd4);
            check_text_byte(6'd47, expected_tag + 8'd5);
            check_text_byte(6'd48, expected_tag + 8'd6);
            check_text_byte(6'd63, expected_tag + 8'd7);
        end
    endtask

    task send_late_update;
        input [11:0] start_x;
        input new_toggle;
        input [9:0] new_position;
        input [7:0] new_tag;
        input [9:0] old_position;
        input [7:0] old_tag;
        integer tick_count;
        begin
            @(negedge clk);
            forced_y = 12'd724;
            forced_x = start_x;
            notch_position = new_position;
            notch_left = new_position - 10'd6;
            notch_right = new_position + 10'd6;
            contour_position = new_position + 10'd100;
            set_texts(new_tag);
            spectrum_config_toggle = new_toggle;

            for (tick_count = 0; tick_count < 6; tick_count = tick_count + 1) begin
                tick;
                if (forced_x < 12'd1319) begin
                    @(negedge clk);
                    forced_x = forced_x + 1'b1;
                end
            end

            if (!dut.spectrum_config_pending_pixel ||
                dut.layout.notch_x !== expected_notch_x(old_position) ||
                spectrum_config_ack_toggle != !new_toggle)
                $fatal(1, "Late update changed committed geometry before atomic commit");
            check_text_byte(6'd0, old_tag);

            @(negedge clk);
            forced_y = 0;
            forced_x = 0;
            repeat (4) tick;
            if (!dut.spectrum_config_pending_pixel ||
                dut.layout.notch_x !== expected_notch_x(old_position))
                $fatal(1, "Pending configuration committed outside vblank");

            @(negedge clk);
            forced_y = 12'd720;
            forced_x = 0;
            for (tick_count = 0; tick_count < 80; tick_count = tick_count + 1) begin
                if (spectrum_config_ack_toggle == new_toggle)
                    tick_count = 80;
                else
                    tick;
            end
            if (spectrum_config_ack_toggle != new_toggle ||
                dut.spectrum_config_pending_pixel)
                $fatal(1, "Late update was not committed in the next vblank");
            check_committed_snapshot(new_position, new_tag);
        end
    endtask

    initial begin
        integer wait_count;
        set_texts(8'h40);
        repeat (3) tick;
        @(negedge clk);
        reset = 0;
        forced_y = 12'd720;
        forced_x = 0;
        spectrum_config_toggle = 1;

        for (wait_count = 0;
             wait_count < 80 && spectrum_config_ack_toggle != 1;
             wait_count = wait_count + 1) begin
            tick;
        end
        if (spectrum_config_ack_toggle != 1)
            $fatal(1, "Initial spectrum configuration did not commit");
        check_committed_snapshot(10'd256, 8'h40);

        send_late_update(12'd1319, 1'b0, 10'd384, 8'h50, 10'd256, 8'h40);
        send_late_update(12'd1317, 1'b1, 10'd512, 8'h60, 10'd384, 8'h50);
        send_late_update(12'd1316, 1'b0, 10'd640, 8'h70, 10'd512, 8'h60);

        @(negedge clk);
        forced_y = 0;
        forced_x = 0;
        repeat (4) tick;
        $display("PASS: atomic geometry/text commits at vblank tail and next-frame deferral");
        $finish;
    end
endmodule

`default_nettype wire
