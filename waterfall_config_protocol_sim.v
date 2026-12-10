`timescale 1ns/1ps
`default_nettype none

module waterfall_config_protocol_sim;
    reg clk = 0, reset = 1, rx_valid = 0, pixel_ack = 0, memory_ack = 0;
    reg clear_request = 0;
    wire clear_busy;
    reg [7:0] rx_data = 0;
    wire config_toggle, display_mode, range_valid;
    wire [3:0] overlay_flags;
    wire [7:0] overlay_intensity;
    wire [31:0] center, left, right, range_id;
    wire [15:0] clear_revision;
    wire [127:0] label0, label1, label2;
    wire [4:0] length0, length1, length2;
    reg [7:0] payload [0:54];
    reg [7:0] checksum;
    integer i;
    always #5 clk = ~clk;
    waterfall_config_protocol #(.CLK_HZ(1000)) dut (
        .clk(clk), .reset(reset), .rx_data(rx_data), .rx_valid(rx_valid),
        .clear_request(clear_request), .clear_busy(clear_busy),
        .pixel_ack(pixel_ack), .memory_ack(memory_ack),
        .config_toggle(config_toggle), .display_mode(display_mode),
        .overlay_flags(overlay_flags), .overlay_intensity(overlay_intensity),
        .center(center), .left(left), .right(right), .range_id(range_id),
        .range_valid(range_valid), .clear_revision(clear_revision),
        .label0(label0), .label1(label1), .label2(label2),
        .length0(length0), .length1(length1), .length2(length2)
    );
    function [7:0] crc_byte;
        input [7:0] current, value;
        reg [7:0] work;
        integer bit_number;
        begin
            work = current ^ value;
            for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1)
                work = work[7] ? (work << 1) ^ 8'h07 : work << 1;
            crc_byte = work;
        end
    endfunction
    task send_byte;
        input [7:0] value;
        begin
            @(negedge clk); rx_data = value; rx_valid = 1;
            @(negedge clk); rx_valid = 0;
            repeat (78) @(negedge clk);
        end
    endtask
    task send_command;
        input [7:0] cmd, size;
        input reg bad_crc;
        begin
            checksum = crc_byte(crc_byte(crc_byte(0, 1), cmd), size);
            send_byte(8'ha5); send_byte(1); send_byte(cmd); send_byte(size);
            for (i = 0; i < size; i = i + 1) begin
                checksum = crc_byte(checksum, payload[i]);
                send_byte(payload[i]);
            end
            send_byte(bad_crc ? checksum ^ 1 : checksum);
        end
    endtask
    initial begin
        repeat (3) @(negedge clk); reset = 0;
        payload[0] = 1;
        send_command(8'h10, 1, 0);
        wait(config_toggle == 1);
        if (!display_mode) $fatal(1, "Mode not published");
        payload[0] = 8'h0f; payload[1] = 8'h40;
        payload[2] = 0; payload[3] = 8'h80; payload[4] = 0; payload[5] = 0;
        payload[6] = 0; payload[7] = 8'h00; payload[8] = 8'hff; payload[9] = 8'hff;
        payload[10] = 0; payload[11] = 0; payload[12] = 1; payload[13] = 0;
        send_command(8'h11, 14, 0);
        if (overlay_flags != 0) $fatal(1, "Snapshot changed before both ACKs");
        pixel_ack = config_toggle;
        repeat (5) @(negedge clk);
        if (overlay_flags != 0) $fatal(1, "Snapshot changed before memory ACK");
        memory_ack = config_toggle;
        wait(config_toggle == 0);
        if (overlay_flags != 15 || overlay_intensity != 8'h40 ||
            center != 32'h00008000 || left != 32'hffff0000 || right != 32'h00010000)
            $fatal(1, "Overlay snapshot incorrect");
        pixel_ack = 0; memory_ack = 0;
        for (i = 0; i < 55; i = i + 1) payload[i] = 8'h20;
        payload[0] = 8'h78; payload[1] = 8'h56; payload[2] = 8'h34; payload[3] = 8'h12;
        payload[4] = 2; payload[5] = "1"; payload[6] = "0";
        payload[21] = 1; payload[22] = "2";
        payload[38] = 1; payload[39] = "3";
        send_command(8'h12, 55, 0);
        wait(config_toggle == 1);
        if (!range_valid || range_id != 32'h12345678 ||
            length0 != 2 || length1 != 1 || length2 != 1 ||
            label0[127:112] != "10" || label1[127:120] != "2" ||
            label2[127:120] != "3")
            $fatal(1, "RF scale snapshot incorrect");
        pixel_ack = 1; memory_ack = 1;
        send_command(8'h13, 0, 0);
        wait(config_toggle == 0);
        if (clear_revision != 1) $fatal(1, "Clear revision missing");
        pixel_ack = 0; memory_ack = 0;
        payload[0] = 0;
        send_command(8'h10, 1, 1);
        repeat (10) @(negedge clk);
        if (!display_mode || config_toggle != 0) $fatal(1, "Bad CRC changed mode");
        payload[0] = 2;
        send_command(8'h10, 1, 0);
        if (!display_mode || config_toggle != 0) $fatal(1, "Invalid mode accepted");
        send_byte(0); send_byte(8'ha5); send_byte(1); send_byte(8'h13);
        send_byte(0);
        if (clear_revision != 1) $fatal(1, "Binary payload changed config");
        repeat (110) @(negedge clk);
        payload[0] = 1;
        send_command(8'h10, 1, 0);
        wait(config_toggle != pixel_ack);
        @(negedge clk); clear_request = 1;
        @(negedge clk); clear_request = 0;
        repeat (5) @(negedge clk);
        if (!clear_busy || !display_mode || !range_valid)
            $fatal(1, "clear changed an unacknowledged waterfall snapshot");
        pixel_ack = config_toggle;
        repeat (5) @(negedge clk);
        if (!clear_busy || !display_mode)
            $fatal(1, "clear did not wait for memory ACK");
        memory_ack = config_toggle;
        wait(config_toggle != pixel_ack);
        if (display_mode || range_valid || overlay_flags ||
            length0 || length1 || length2 || clear_revision != 2)
            $fatal(1, "waterfall clear snapshot incorrect");
        pixel_ack = config_toggle;
        repeat (5) @(negedge clk);
        if (!clear_busy) $fatal(1, "clear completed before memory ACK");
        memory_ack = config_toggle;
        repeat (10) @(negedge clk);
        if (clear_busy) $fatal(1, "waterfall clear did not complete");
        $display("PASS: waterfall ASCII configuration, CRC and two-domain ACK");
        $finish;
    end
endmodule

`default_nettype wire
