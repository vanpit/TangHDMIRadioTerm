`timescale 1ns/1ps
`default_nettype none

module callsign_protocol_sim;
    reg clk = 0;
    reg serial_rx = 1;
    wire [7:0] rx_data;
    wire rx_valid;
    wire [127:0] callsign;
    wire [4:0] callsign_length;
    wire [127:0] callsign_colors;
    wire [127:0] frequency;
    wire [4:0] frequency_length;
    wire [23:0] frequency_color;
    wire [127:0] alert;
    wire [4:0] alert_length;
    wire [23:0] alert_color;
    wire alert_blink, alert_phase;
    wire clear_all_request;
    integer clear_requests = 0;
    integer blink_cycles_remaining;

    always #5 clk = ~clk;
    always @(posedge clk)
        if (clear_all_request) clear_requests <= clear_requests + 1;

    uart_rx #(.CLK_HZ(27000000), .BAUD(3000000)) receiver (
        .clk(clk), .rx(serial_rx), .data(rx_data), .data_valid(rx_valid)
    );

    callsign_protocol #(.CLK_HZ(2000)) dut (
        .clk(clk), .rx_data(rx_data), .rx_valid(rx_valid),
        .clear_all_request(clear_all_request),
        .callsign(callsign), .callsign_length(callsign_length),
        .callsign_colors(callsign_colors),
        .frequency(frequency), .frequency_length(frequency_length),
        .frequency_color(frequency_color),
        .alert(alert), .alert_length(alert_length),
        .alert_color(alert_color), .alert_blink(alert_blink),
        .alert_phase(alert_phase)
    );

    function [7:0] crc8_next;
        input [7:0] current_crc;
        input [7:0] value;
        reg [7:0] work;
        integer bit_number;
        begin
            work = current_crc ^ value;
            for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1)
                if (work[7])
                    work = (work << 1) ^ 8'h07;
                else
                    work = work << 1;
            crc8_next = work;
        end
    endfunction

    task send_byte;
        input [7:0] value;
        integer bit_number;
        begin
            serial_rx = 1'b0;
            repeat (9) @(negedge clk);
            for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1) begin
                serial_rx = value[bit_number];
                repeat (9) @(negedge clk);
            end
            serial_rx = 1'b1;
            repeat (9) @(negedge clk);
        end
    endtask

    task send_frame;
        input [127:0] payload;
        input [7:0] length;
        input [7:0] command_code;
        input corrupt_crc;
        reg [7:0] checksum;
        reg [7:0] value;
        integer index;
        begin
            checksum = 0;
            send_byte(8'hA5);
            value = 8'h01; send_byte(value); checksum = crc8_next(checksum, value);
            value = command_code; send_byte(value); checksum = crc8_next(checksum, value);
            value = length; send_byte(value); checksum = crc8_next(checksum, value);
            for (index = 0; index < length; index = index + 1) begin
                value = payload[127 - index * 8 -: 8];
                send_byte(value);
                checksum = crc8_next(checksum, value);
            end
            if (corrupt_crc)
                checksum = checksum ^ 8'h01;
            send_byte(checksum);
        end
    endtask

    initial begin
        #1;
        if (callsign_length !== 0 || frequency_length !== 0 ||
            callsign !== {16{8'h20}} || frequency !== {16{8'h20}} ||
            callsign_colors !== {16{8'hff}} || frequency_color !== 24'h4080ff ||
            alert !== {16{8'h20}} || alert_length !== 0 ||
            alert_color !== 24'hff0000 || alert_blink !== 0 || alert_phase !== 1)
            $fatal(1, "Protocol did not start with empty entries");

        send_frame(128'h12A55600000000000000000000000000, 3, 8'h06, 0);
        if (frequency_color !== 24'h12a556)
            $fatal(1, "Frequency color was not accepted before frequency");
        send_frame(128'hABCDEF00000000000000000000000000, 2, 8'h06, 0);
        send_frame(128'hABCDEF01000000000000000000000000, 4, 8'h06, 0);
        send_frame(128'hABCDEF00000000000000000000000000, 3, 8'h06, 1);
        send_frame(128'h00000000000000000000000000000000, 0, 8'h06, 0);
        if (frequency_color !== 24'h12a556)
            $fatal(1, "Invalid frequency color frame changed the color");

        send_frame(128'hE0000000000000000000000000000000, 1, 8'h05, 0);
        if (callsign_colors !== {16{8'hff}})
            $fatal(1, "Colors accepted without a callsign");

        send_frame(128'h5351384D535800000000000000000000, 6, 8'h01, 0);
        #1;
        if (callsign_length !== 6 || callsign[127 -: 48] !== 48'h5351384D5358)
            $fatal(1, "Valid callsign frame was not accepted");

        send_frame(128'hE01C03FFA50000000000000000000000, 6, 8'h05, 0);
        if (callsign_colors[127 -: 48] !== 48'hE01C03FFA500)
            $fatal(1, "Valid color frame was not accepted");
        send_frame(128'h00000000000000000000000000000000, 5, 8'h05, 0);
        send_frame(128'h00000000000000000000000000000000, 7, 8'h05, 0);
        send_frame(128'h00000000000000000000000000000000, 6, 8'h05, 1);
        if (callsign_colors[127 -: 48] !== 48'hE01C03FFA500)
            $fatal(1, "Invalid color frame changed the colors");

        send_frame(128'h41424300000000000000000000000000, 3, 8'h01, 1);
        #1;
        if (callsign_length !== 6 || callsign[127 -: 48] !== 48'h5351384D5358)
            $fatal(1, "Frame with bad CRC changed the callsign");

        send_frame(128'h5351383F000000000000000000000000, 4, 8'h01, 0);
        #1;
        if (callsign_length !== 6 || callsign[127 -: 48] !== 48'h5351384D5358)
            $fatal(1, "Calls sign with unsupported character was accepted");

        send_frame(128'h3134342E333030204D687A0000000000, 11, 8'h02, 0);
        #1;
        if (frequency_length !== 11 ||
            frequency[127 -: 88] !== 88'h3134342E333030204D687A ||
            callsign_length !== 6 || callsign_colors[127 -: 48] !== 48'hE01C03FFA500 ||
            frequency_color !== 24'h12a556)
            $fatal(1, "Frequency frame was not accepted independently of the callsign");

        send_frame(128'h414C4552542031000000000000000000, 7, 8'h07, 0);
        if (alert_length !== 7 || alert[127 -: 56] !== "ALERT 1" ||
            alert[71:0] !== {9{8'h20}} || frequency_length !== 11)
            $fatal(1, "Alert text was not accepted independently");
        send_frame(128'h4241443F000000000000000000000000, 4, 8'h07, 0);
        send_frame(128'h42414400000000000000000000000000, 3, 8'h07, 1);
        if (alert_length !== 7 || alert[127 -: 56] !== "ALERT 1")
            $fatal(1, "Invalid alert changed the text");
        send_frame(128'h4142434445464748494A4B4C4D4E4F50, 16, 8'h07, 0);
        if (alert_length !== 16 || alert !== 128'h4142434445464748494A4B4C4D4E4F50)
            $fatal(1, "Maximum-length alert was not accepted");
        send_frame(128'h414C4552542031000000000000000000, 7, 8'h07, 0);
        send_frame(128'h12A55601000000000000000000000000, 4, 8'h08, 0);
        if (alert_color !== 24'h12a556 || alert_blink !== 1 || alert_phase !== 1)
            $fatal(1, "Alert style was not accepted");
        // The UART task returns after the receiver already accepted the CRC,
        // so measure the remaining phase from the protocol's live counter.
        blink_cycles_remaining = 1000 - dut.blink_count;
        if (blink_cycles_remaining < 1)
            $fatal(1, "Blink counter was outside its visible phase");
        repeat (blink_cycles_remaining - 1) @(posedge clk);
        #1;
        if (alert_phase !== 1)
            $fatal(1, "Blink visible phase was too short");
        @(posedge clk); #1;
        if (alert_phase !== 0)
            $fatal(1, "Blink did not hide after half a second");
        repeat (999) @(posedge clk);
        #1;
        if (alert_phase !== 0)
            $fatal(1, "Blink hidden phase was too short");
        @(posedge clk); #1;
        if (alert_phase !== 1)
            $fatal(1, "Blink did not reappear after half a second");
        send_frame(128'hFFFFFF02000000000000000000000000, 4, 8'h08, 0);
        send_frame(128'hFFFFFF00000000000000000000000000, 3, 8'h08, 0);
        send_frame(128'hFFFFFF00000000000000000000000000, 4, 8'h08, 1);
        if (alert_color !== 24'h12a556 || alert_blink !== 1)
            $fatal(1, "Invalid alert style changed its state");
        send_frame(0, 0, 8'h09, 1);
        send_frame(128'h41000000000000000000000000000000, 1, 8'h09, 0);
        if (alert_length !== 7)
            $fatal(1, "Invalid clear alert removed the text");
        send_frame(0, 0, 8'h09, 0);
        if (alert_length !== 0 || alert !== {16{8'h20}} ||
            alert_color !== 24'h12a556 || alert_blink !== 1 ||
            callsign_length !== 6 || frequency_length !== 11)
            $fatal(1, "Clear alert changed unrelated state or its style");
        send_frame(128'h41000000000000000000000000000000, 1, 8'h07, 0);
        if (alert_phase !== 1 || alert_length !== 1)
            $fatal(1, "New alert did not start visible");
        send_frame(128'h11223300000000000000000000000000, 4, 8'h08, 0);
        repeat (2100) @(posedge clk);
        #1;
        if (alert_phase !== 1 || alert_blink !== 0 || alert_color !== 24'h112233)
            $fatal(1, "Steady alert did not remain visible");

        send_frame(128'hFF000000000000000000000000000000, 3, 8'h06, 0);
        if (frequency_color !== 24'hff0000 || frequency_length !== 11 ||
            callsign_colors[127 -: 48] !== 48'hE01C03FFA500)
            $fatal(1, "Frequency color changed other display state");
        send_frame(128'h3134342E333030204D687A0000000000, 11, 8'h02, 0);
        if (frequency_color !== 24'hff0000)
            $fatal(1, "Frequency update reset its color");

        send_frame(128'h3134342E333030000000000000000000, 7, 8'h02, 1);
        #1;
        if (frequency_length !== 11 ||
            frequency[127 -: 88] !== 88'h3134342E333030204D687A)
            $fatal(1, "Frame with bad CRC changed the frequency");

        send_frame(128'h00000000000000000000000000000000, 0, 8'h03, 1);
        #1;
        if (callsign_length !== 6 || frequency_length !== 11 ||
            frequency_color !== 24'hff0000)
            $fatal(1, "Clear command with bad CRC changed an entry");

        send_frame(128'h00000000000000000000000000000000, 0, 8'h03, 0);
        #1;
        if (callsign_length !== 0 || frequency_length !== 0 ||
            callsign !== {16{8'h20}} || frequency !== {16{8'h20}} ||
            callsign_colors !== {16{8'hff}} || frequency_color !== 24'h4080ff ||
            alert_length !== 0 || alert !== {16{8'h20}} ||
            alert_color !== 24'hff0000 || alert_blink !== 0 || alert_phase !== 1)
            $fatal(1, "Valid clear command did not clear both entries");

        send_frame(128'h412F2D00000000000000000000000000, 3, 8'h01, 0);
        send_frame(128'hE01C0300000000000000000000000000, 3, 8'h05, 0);
        if (callsign_colors[127 -: 24] !== 24'hE01C03)
            $fatal(1, "Colors for punctuation were not accepted");
        send_frame(128'h412F2D00000000000000000000000000, 3, 8'h01, 0);
        if (callsign_colors !== {16{8'hff}})
            $fatal(1, "New callsign did not reset colors");
        send_frame(128'h4142434445464748494A4B4C4D4E4F50, 16, 8'h01, 0);
        send_frame(128'h000102030405060708090A0B0C0D0E0F, 16, 8'h05, 0);
        if (callsign_colors !== 128'h000102030405060708090A0B0C0D0E0F)
            $fatal(1, "Colors for 16-character callsign were not accepted");

        send_frame(128'h31000000000000000000000000000000, 1, 8'h02, 0);
        send_frame(128'h41000000000000000000000000000000, 1, 8'h07, 0);
        send_frame(0, 0, 8'h14, 1);
        send_frame(128'h41000000000000000000000000000000, 1, 8'h14, 0);
        if (clear_requests != 0 || callsign_length != 16 || frequency_length != 1 ||
            alert_length != 1)
            $fatal(1, "invalid CLEAR_ALL altered the display");
        send_frame(0, 0, 8'h14, 0);
        if (clear_requests != 1 || callsign_length != 0 || frequency_length != 0 ||
            alert_length != 0 || callsign_colors !== {16{8'hff}} ||
            frequency_color !== 24'h4080ff || alert_color !== 24'hff0000)
            $fatal(1, "valid CLEAR_ALL did not restore the main display");
        send_frame(0, 0, 8'h14, 0);
        if (clear_requests != 2 || callsign_length != 0 || frequency_length != 0 ||
            alert_length != 0)
            $fatal(1, "repeated CLEAR_ALL changed the empty state");

        $display("PASS: callsign and frequency frames with CRC validation");
        $finish;
    end
endmodule

`default_nettype wire
