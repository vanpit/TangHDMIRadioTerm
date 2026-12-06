`timescale 1ns/1ps
`default_nettype none

module main_config_cdc_sim;
    reg clk = 0;
    always #5 clk = ~clk;

    reg reset = 1;
    reg main_config_toggle = 0;
    wire main_config_ack_toggle;
    reg [127:0] callsign = {16{8'h20}};
    reg [4:0] callsign_length = 0;
    reg [127:0] callsign_colors = {16{8'hff}};
    reg [127:0] frequency = {16{8'h20}};
    reg [4:0] frequency_length = 0;
    reg [23:0] frequency_color = 24'h4080ff;
    reg [127:0] alert = {16{8'h20}};
    reg [4:0] alert_length = 0;
    reg [23:0] alert_color = 24'hff0000;

    wire hsync, vsync, active;
    wire [23:0] rgb;

    video dut (
        .clk(clk), .reset(reset),
        .h_active(12'd1280), .h_total(12'd1320),
        .h_sync_start(12'd1280), .h_sync_end(12'd1290),
        .h_sync_positive(1'b1),
        .v_active(12'd720), .v_total(12'd725),
        .v_sync_start(12'd720), .v_sync_end(12'd721),
        .v_sync_positive(1'b1),
        .callsign(callsign), .callsign_length(callsign_length),
        .callsign_colors(callsign_colors),
        .frequency(frequency), .frequency_length(frequency_length),
        .frequency_color(frequency_color),
        .alert(alert), .alert_length(alert_length),
        .alert_color(alert_color), .alert_phase(1'b1),
        .main_config_toggle(main_config_toggle),
        .main_config_ack_toggle(main_config_ack_toggle),
        .packet_ready_toggle(1'b0), .packet_ack_toggle(),
        .spectrum_read_bank(),
        .spectrum_config_toggle(1'b0),
        .spectrum_config_ack_toggle(),
        .spectrum_enable(1'b0),
        .passband_enable(1'b0), .passband_left(10'd0),
        .passband_right(10'd1023),
        .notch_enable(1'b0), .notch_position(10'd512),
        .notch_left(10'd508), .notch_right(10'd516),
        .contour_enable(1'b0), .contour_position(10'd512),
        .contour_width(10'd64),
        .width_text({16{8'h20}}), .width_length(5'd0),
        .shift_text({16{8'h20}}), .shift_length(5'd0),
        .notch_text({16{8'h20}}), .notch_text_length(5'd0),
        .contour_text({16{8'h20}}), .contour_text_length(5'd0),
        .spectrum_read_addr(),
        .spectrum_amplitude(8'd0), .spectrum_fresh_frame(1'b0),
        .hsync(hsync), .vsync(vsync), .active(active), .rgb(rgb)
    );

    task tick;
        begin
            @(posedge clk);
            #1;
        end
    endtask

    task publish;
        input [127:0] new_callsign;
        input [4:0] new_callsign_length;
        input [127:0] new_callsign_colors;
        input [127:0] new_frequency;
        input [4:0] new_frequency_length;
        input [23:0] new_frequency_color;
        input [127:0] new_alert;
        input [4:0] new_alert_length;
        input [23:0] new_alert_color;
        begin
            callsign = new_callsign;
            callsign_length = new_callsign_length;
            callsign_colors = new_callsign_colors;
            frequency = new_frequency;
            frequency_length = new_frequency_length;
            frequency_color = new_frequency_color;
            alert = new_alert;
            alert_length = new_alert_length;
            alert_color = new_alert_color;
            main_config_toggle = ~main_config_toggle;
            tick;
        end
    endtask

    integer wait_count;
    initial begin
        repeat (3) tick;
        reset = 0;

        callsign = {16{8'h20}};
        callsign[127 -: 8] = "A";
        callsign_length = 1;
        callsign_colors = {16{8'hff}};
        frequency = {16{8'h20}};
        frequency[127 -: 24] = {8'h31, 8'h34, 8'h34};
        frequency_length = 3;
        frequency_color = 24'h4080ff;
        alert = {16{8'h20}};
        alert_length = 0;
        alert_color = 24'hff0000;
        publish(callsign, callsign_length, callsign_colors,
                frequency, frequency_length, frequency_color,
                alert, alert_length, alert_color);

        wait_count = 0;
        while (main_config_ack_toggle != main_config_toggle &&
               wait_count < 960000) begin
            tick;
            wait_count = wait_count + 1;
        end
        if (main_config_ack_toggle != main_config_toggle)
            $fatal(1, "Initial main configuration ACK timeout");
        if (dut.callsign_pixel[127 -: 8] != "A" ||
            dut.frequency_pixel[127 -: 24] != "144")
            $fatal(1, "Initial bundled main configuration was not committed");
        if (dut.callsign_length_pixel != 1 ||
            dut.frequency_length_pixel != 3)
            $fatal(1, "Lengths were not committed atomically");

        reset = 1;
        tick;
        reset = 0;
        main_config_toggle = 0;
        tick;
        callsign = {16{8'h20}};
        callsign[127 -: 8] = "C";
        frequency = {16{8'h20}};
        frequency[127 -: 16] = {8'h35, 8'h30};
        publish(callsign, 1, {16{8'hff}},
                frequency, 2, 24'h00ff00,
                {16{8'h20}}, 0, 24'hff0000);
        wait_count = 0;
        while (main_config_ack_toggle != main_config_toggle &&
               wait_count < 960000) begin
            tick;
            wait_count = wait_count + 1;
        end
        if (main_config_ack_toggle != main_config_toggle)
            $fatal(1, "Post-reset main configuration ACK timeout");
        if (dut.callsign_pixel[127 -: 8] != "C" ||
            dut.frequency_length_pixel != 2)
            $fatal(1, "Transfer did not recover after pixel reset");

        $display("PASS: main screen CDC toggle/ACK, snapshot and reset recovery");
        $finish;
    end
endmodule

`default_nettype wire
