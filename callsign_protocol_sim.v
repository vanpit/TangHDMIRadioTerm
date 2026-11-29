`timescale 1ns/1ps
`default_nettype none

module callsign_protocol_sim;
    reg clk = 0;
    reg [7:0] rx_data = 0;
    reg rx_valid = 0;
    wire [127:0] callsign;
    wire [4:0] callsign_length;
    wire [127:0] callsign_colors;
    wire [127:0] frequency;
    wire [4:0] frequency_length;
    wire [23:0] frequency_color;

    always #5 clk = ~clk;

    callsign_protocol dut (
        .clk(clk), .rx_data(rx_data), .rx_valid(rx_valid),
        .callsign(callsign), .callsign_length(callsign_length),
        .callsign_colors(callsign_colors),
        .frequency(frequency), .frequency_length(frequency_length),
        .frequency_color(frequency_color)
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
        begin
            @(negedge clk);
            rx_data = value;
            rx_valid = 1;
            @(negedge clk);
            rx_valid = 0;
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
            callsign_colors !== {16{8'hff}} || frequency_color !== 24'h4080ff)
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
            callsign_colors !== {16{8'hff}} || frequency_color !== 24'h4080ff)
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

        $display("PASS: callsign and frequency frames with CRC validation");
        $finish;
    end
endmodule

`default_nettype wire
