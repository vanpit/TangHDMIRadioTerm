`timescale 1ns/1ps

module status_panel_banked_sim;
    reg clk = 0, pixel_clk = 0, reset = 1, pixel_reset = 1;
    reg [7:0] rx_data = 0;
    reg rx_valid = 0, vblank = 0;
    wire ascii_valid, clear_request, clear_busy;
    reg active_visible = 0;
    reg [4:0] active_count = 0;
    wire request, visible, write_enable, write_bank;
    wire [4:0] count, write_offset;
    wire [3:0] write_object;
    wire [7:0] write_data, text_data;
    wire order_write_enable, order_write_bank;
    wire [3:0] order_write_address, order_write_data, order_data;
    wire [3:0] work_address;
    wire [87:0] work_descriptor;
    reg [3:0] order_address = 0;
    wire [87:0] descriptor;
    reg [3:0] read_object = 0;
    reg [7:0] text_address = 0;
    reg request_meta = 0, request_sync = 0, active_bank = 0, ack = 0;
    reg [7:0] raw [0:443], encoded [0:447];
    reg [15:0] crc;
    integer i, j, raw_count, encoded_count, code, code_index, length, errors;

    always #5 clk = !clk;
    always #7 pixel_clk = !pixel_clk;

    uart_ascii_gate #(.CLK_HZ(10000)) gate (
        .clk(clk), .rx_data(rx_data), .rx_valid(rx_valid), .ascii_valid(ascii_valid)
    );
    callsign_protocol #(.CLK_HZ(10000)) commands (
        .clk(clk), .rx_data(rx_data), .rx_valid(ascii_valid),
        .clear_all_request(clear_request)
    );
    status_panel_banked_protocol #(.CLK_HZ(10000)) parser (
        .clk(clk), .reset(reset), .rx_data(rx_data), .rx_valid(rx_valid),
        .clear_request(clear_request), .clear_busy(clear_busy),
        .pixel_ack_toggle(ack), .config_toggle(request), .visible(visible),
        .object_count(count), .write_enable(write_enable), .write_bank(write_bank),
        .write_object(write_object), .write_offset(write_offset), .write_data(write_data),
        .order_write_enable(order_write_enable), .order_write_bank(order_write_bank),
        .order_write_address(order_write_address), .order_write_data(order_write_data),
        .work_address(work_address), .work_descriptor(work_descriptor)
    );
    status_panel_banked_memory memory (
        .write_clk(clk), .write_enable(write_enable), .write_bank(write_bank),
        .write_object(write_object), .write_offset(write_offset), .write_data(write_data),
        .order_write_enable(order_write_enable), .order_write_bank(order_write_bank),
        .order_write_address(order_write_address), .order_write_data(order_write_data),
        .work_address(work_address), .work_descriptor(work_descriptor),
        .read_clk(pixel_clk), .read_bank(active_bank),
        .order_address(order_address), .order_data(order_data), .read_object(read_object),
        .descriptor(descriptor), .text_address(text_address), .text_data(text_data)
    );

    always @(posedge pixel_clk) begin
        if (pixel_reset) begin
            request_meta <= 0;
            request_sync <= 0;
            active_bank <= 0;
            ack <= 0;
            active_visible <= 0;
            active_count <= 0;
        end else begin
            request_meta <= request;
            request_sync <= request_meta;
            if (vblank && request_sync != ack) begin
                active_bank <= request_sync;
                ack <= request_sync;
                active_visible <= visible;
                active_count <= count;
            end
        end
    end

    function [15:0] crc_byte;
        input [15:0] current;
        input [7:0] value;
        reg [15:0] work;
        integer k;
        begin
            work = current ^ {value, 8'h00};
            for (k = 0; k < 8; k = k + 1)
                work = work[15] ? (work << 1) ^ 16'h1021 : (work << 1);
            crc_byte = work;
        end
    endfunction

    function [7:0] crc8_byte;
        input [7:0] current, value;
        reg [7:0] work;
        integer k;
        begin
            work = current ^ value;
            for (k = 0; k < 8; k = k + 1)
                work = work[7] ? (work << 1) ^ 8'h07 : work << 1;
            crc8_byte = work;
        end
    endfunction

    task send_clear;
        input bad_crc;
        reg [7:0] sum;
        begin
            sum = crc8_byte(crc8_byte(crc8_byte(0, 1), 8'h14), 0);
            send_byte(8'ha5); send_byte(1); send_byte(8'h14); send_byte(0);
            send_byte(sum ^ bad_crc);
            repeat (5) @(negedge clk);
        end
    endtask

    task send_byte;
        input [7:0] value;
        begin
            @(negedge clk); rx_data = value; rx_valid = 1;
            @(negedge clk); rx_valid = 0;
        end
    endtask

    task prepare_frame;
        input integer number;
        begin
            length = 4 + 27 * number;
            raw_count = 6 + length + 2;
            raw[0] = 1; raw[1] = 8'h20;
            raw[2] = length; raw[3] = length >> 8;
            raw[4] = 0; raw[5] = 0;
            raw[6] = 1; raw[7] = 1; raw[8] = number; raw[9] = 0;
            for (j = 0; j < number; j = j + 1) begin
                raw[10 + 27*j] = j;
                raw[11 + 27*j] = 17 + 50*j;
                raw[12 + 27*j] = (17 + 50*j) >> 8;
                raw[13 + 27*j] = 24;
                raw[14 + 27*j] = 1;
                raw[15 + 27*j] = 2;
                raw[16 + 27*j] = 8'h40;
                raw[17 + 27*j] = 8'h80;
                raw[18 + 27*j] = 8'hff;
                raw[19 + 27*j] = 1;
                raw[20 + 27*j] = 2;
                raw[21 + 27*j] = "A" + j;
                raw[22 + 27*j] = "B";
                for (i = 2; i < 16; i = i + 1)
                    raw[21 + 27*j + i] = 8'h20;
            end
        end
    endtask

    task send_frame;
        input corrupt_crc;
        input settle;
        begin
            crc = 16'hffff;
            for (i = 0; i < raw_count - 2; i = i + 1)
                crc = crc_byte(crc, raw[i]);
            raw[raw_count-2] = crc[7:0] ^ corrupt_crc;
            raw[raw_count-1] = crc[15:8];
            code_index = 0; code = 1; encoded_count = 1;
            for (i = 0; i < raw_count; i = i + 1) begin
                if (raw[i] == 0) begin
                    encoded[code_index] = code;
                    code_index = encoded_count;
                    encoded_count = encoded_count + 1;
                    code = 1;
                end else begin
                    encoded[encoded_count] = raw[i];
                    encoded_count = encoded_count + 1;
                    code = code + 1;
                    if (code == 255) begin
                        encoded[code_index] = code;
                        code_index = encoded_count;
                        encoded_count = encoded_count + 1;
                        code = 1;
                    end
                end
            end
            encoded[code_index] = code;
            send_byte(0);
            for (i = 0; i < encoded_count; i = i + 1)
                send_byte(encoded[i]);
            send_byte(0);
            if (settle) repeat (3000) @(negedge clk);
            else repeat (5) @(negedge clk);
        end
    endtask

    task commit;
        begin
            repeat (4) @(negedge pixel_clk);
            vblank = 1;
            repeat (2) @(negedge pixel_clk);
            vblank = 0;
            repeat (5) @(negedge clk);
        end
    endtask

    task check_text;
        input [7:0] address, expected;
        begin
            @(negedge pixel_clk); text_address = address;
            repeat (2) @(posedge pixel_clk); #1;
            if (text_data !== expected)
                $fatal(1, "text[%h] got %h expected %h", address, text_data, expected);
        end
    endtask

    task expect_rejected;
        input expected_toggle;
        begin
            send_frame(0, 1);
            if (request !== expected_toggle || active_bank !== expected_toggle)
                $fatal(1, "invalid frame was accepted");
            check_text(0, "A");
        end
    endtask

    initial begin
        repeat (4) @(negedge clk);
        reset = 0;
        pixel_reset = 0;
        prepare_frame(16);
        for (j = 0; j < 16; j = j + 1) begin
            raw[11 + 27*j] = 17 + 50*(15-j);
            raw[12 + 27*j] = (17 + 50*(15-j)) >> 8;
        end
        raw[13] = 200; raw[14] = 0; raw[20] = 16;
        raw[13 + 27*15] = 64; raw[14 + 27*15] = 1;
        raw[20 + 27*15] = 16;
        for (i = 0; i < 16; i = i + 1) begin
            raw[21 + i] = "A" + i;
            raw[21 + 27*15 + i] = "a" + i;
        end
        send_frame(0, 0);
        prepare_frame(1);
        raw[21] = "Z";
        send_frame(0, 1);
        if (request !== 1 || active_bank !== 0 || count !== 16)
            $fatal(1, "frame during preparation changed pending configuration");
        prepare_frame(1);
        raw[21] = "Z";
        send_frame(0, 1);
        if (request !== 1 || active_bank !== 0)
            $fatal(1, "frame while waiting for ACK modified request");
        commit();
        if (active_bank !== 1 || ack !== 1)
            $fatal(1, "bank did not commit on VBLANK");
        check_text(0, "A");
        check_text(8'h0f, "P");
        check_text(8'hf0, "a");
        check_text(8'hff, "p");
        @(negedge pixel_clk); read_object = 5;
        repeat (2) @(posedge pixel_clk); #1;
        if (descriptor[23:8] !== 16'd517 ||
            descriptor[39:24] !== 16'd280 || descriptor[87:80] !== 2)
            $fatal(1, "descriptor decode incorrect: %h", descriptor);
        @(negedge pixel_clk); order_address = 0;
        repeat (2) @(posedge pixel_clk); #1;
        if (order_data !== 15) $fatal(1, "first sorted object incorrect");
        @(negedge pixel_clk); order_address = 15;
        repeat (2) @(posedge pixel_clk); #1;
        if (order_data !== 0) $fatal(1, "last sorted object incorrect");

        prepare_frame(1); raw[1] = 8'h11; expect_rejected(1);
        prepare_frame(1); raw[15] = 5; expect_rejected(1);
        prepare_frame(1); raw[12] = 5; expect_rejected(1);
        prepare_frame(1); raw[14] = 3; expect_rejected(1);
        prepare_frame(1); raw[19] = 2; expect_rejected(1);
        prepare_frame(1); raw[20] = 17; expect_rejected(1);
        prepare_frame(1); raw[10] = 16; expect_rejected(1);
        prepare_frame(1); raw[8] = 17; expect_rejected(1);
        prepare_frame(1); raw[9] = 1; expect_rejected(1);
        prepare_frame(2); raw[37] = 0; expect_rejected(1);
        prepare_frame(2); raw[38] = raw[11]; raw[39] = raw[12]; expect_rejected(1);
        prepare_frame(1); raw[21] = 8'h01; expect_rejected(1);
        prepare_frame(1); raw[2] = 30; expect_rejected(1);
        prepare_frame(1); raw_count = raw_count + 1; raw[raw_count-3] = 8'h41;
        expect_rejected(1);
        prepare_frame(1); send_frame(1, 1);
        if (request !== 1) $fatal(1, "bad CRC accepted");
        check_text(0, "A");
        send_byte(0); send_byte(5); send_byte(1); send_byte(2); send_byte(0);
        repeat (20) @(negedge clk);
        if (request !== 1) $fatal(1, "truncated COBS frame accepted");
        check_text(0, "A");

        prepare_frame(1); raw[20] = 16;
        for (i = 0; i < 16; i = i + 1) raw[21 + i] = "Z" - i;
        send_frame(0, 1);
        if (request !== 0 || active_bank !== 1)
            $fatal(1, "second frame changed bank before VBLANK");
        check_text(0, "A");
        check_text(8'h0f, "P");
        commit();
        check_text(0, "Z");
        check_text(8'h0f, "K");
        prepare_frame(0);
        send_frame(0, 1);
        if (request !== 1 || active_bank !== 0 || count !== 0)
            $fatal(1, "empty configuration was not queued");
        check_text(0, "Z");
        commit();
        if (active_bank !== 1 || count !== 0)
            $fatal(1, "empty configuration did not remove objects");
        prepare_frame(1); send_frame(0, 1); commit();
        if (!active_visible || active_count != 1)
            $fatal(1, "panel setup failed");
        prepare_frame(1); raw[21] = "Z"; send_frame(0, 1);
        if (request == ack) $fatal(1, "expected publication awaiting VBLANK");
        send_clear(1);
        if (clear_busy) $fatal(1, "bad CLEAR_ALL CRC accepted");
        send_clear(0);
        send_clear(0);
        if (!clear_busy || request == ack)
            $fatal(1, "clear not retained: busy=%b request=%b ack=%b gate=%d parser=%d",
                   clear_busy, request, ack, gate.state, commands.state);
        commit();
        repeat (8) @(negedge clk);
        if (!clear_busy || request == ack || visible || count != 0)
            $fatal(1, "empty panel publication was not queued after old ACK");
        commit();
        repeat (8) @(negedge clk);
        if (clear_busy || active_visible || active_count != 0)
            $fatal(1, "clear did not complete at VBLANK");
        commit();
        if (active_visible || active_count != 0 || request != ack)
            $fatal(1, "older publication restored the panel");

        prepare_frame(16); send_frame(0, 0);
        if (parser.post_state == 0) $fatal(1, "expected panel validation");
        send_clear(0);
        repeat (20) @(negedge clk);
        if (!clear_busy || visible || count != 0)
            $fatal(1, "clear during validation was lost");
        commit();
        repeat (8) @(negedge clk);
        if (clear_busy || active_visible || active_count != 0)
            $fatal(1, "clear during validation did not complete");
        $display("PASS: banked panel protocol, distributed RAM and VBLANK ownership");
        $finish;
    end
endmodule
