`timescale 1ns/1ps
`default_nettype none

module status_panel_video_sim;
    reg clk = 0, pixel_clk = 0, reset = 1;
    reg [7:0] rx_data = 0;
    reg rx_valid = 0;
    wire ascii_valid, clear_request, clear_busy;
    reg waterfall_toggle = 0;
    wire request, ack, visible, bank;
    wire [4:0] count, write_offset;
    wire write_enable, write_bank, order_write_enable, order_write_bank;
    wire [3:0] write_object, order_write_address, order_write_data, work_address;
    wire [3:0] order_address, order_data, descriptor_address;
    wire [7:0] write_data, text_address, text_data;
    wire [87:0] descriptor, work_descriptor;
    wire hsync, vsync, active;
    wire [23:0] rgb;
    reg [7:0] raw [0:38], encoded [0:40];
    reg [15:0] crc;
    reg [11:0] px [0:10], py [0:10];
    reg bank_delay [0:10];
    integer i, n, code, code_index, k, checks_a = 0, checks_b = 0, lit_a = 0, lit_b = 0;
    integer checks_empty = 0;
    reg monitor = 0, monitor_empty = 0, expected;
    reg [23:0] reference_color;

    always #5 clk = ~clk;
    always #7 pixel_clk = ~pixel_clk;

    uart_ascii_gate gate (
        .clk(clk), .rx_data(rx_data), .rx_valid(rx_valid), .ascii_valid(ascii_valid)
    );
    callsign_protocol commands (
        .clk(clk), .rx_data(rx_data), .rx_valid(ascii_valid),
        .clear_all_request(clear_request)
    );
    status_panel_banked_protocol parser (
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
        .read_clk(pixel_clk), .read_bank(bank), .order_address(order_address),
        .order_data(order_data), .read_object(descriptor_address), .descriptor(descriptor),
        .text_address(text_address), .text_data(text_data)
    );
    video #(.WATERFALL_ENABLE(1)) dut (
        .clk(pixel_clk), .reset(reset),
        .sdram_testing(1'b0), .sdram_passed(1'b0), .sdram_failed(1'b0),
        .h_active(12'd160), .h_total(12'd280),
        .h_sync_start(12'd200), .h_sync_end(12'd220), .h_sync_positive(1'b1),
        .v_active(12'd120), .v_total(12'd125),
        .v_sync_start(12'd122), .v_sync_end(12'd124), .v_sync_positive(1'b1),
        .callsign(128'h41202020202020202020202020202020), .callsign_length(5'd1),
        .callsign_colors({16{8'hff}}), .frequency(128'd0), .frequency_length(5'd0),
        .frequency_color(24'd0), .alert(128'd0), .alert_length(5'd0),
        .alert_color(24'd0), .alert_phase(1'b1),
        .main_config_toggle(1'b1), .packet_ready_toggle(1'b0),
        .status_panel_config_toggle(request), .status_panel_config_ack_toggle(ack),
        .status_panel_visible(visible), .status_panel_count(count),
        .status_panel_read_bank(bank), .status_order_address(order_address),
        .status_order_data(order_data), .status_descriptor_address(descriptor_address),
        .status_descriptor(descriptor), .status_text_address(text_address),
        .status_text_data(text_data),
        .spectrum_config_toggle(1'b1), .spectrum_enable(1'b1),
        .passband_enable(1'b0), .passband_left(10'd0), .passband_right(10'd0),
        .notch_enable(1'b0), .notch_position(10'd0), .notch_left(10'd0), .notch_right(10'd0),
        .contour_enable(1'b0), .contour_position(10'd0), .contour_width(10'd0),
        .width_text(128'd0), .width_length(5'd0), .shift_text(128'd0), .shift_length(5'd0),
        .notch_text(128'd0), .notch_text_length(5'd0),
        .contour_text(128'd0), .contour_text_length(5'd0),
        .spectrum_amplitude(8'd0), .spectrum_fresh_frame(1'b0),
        .waterfall_config_toggle(waterfall_toggle), .waterfall_memory_ack(waterfall_toggle),
        .waterfall_mode(1'b1), .waterfall_flags(4'hf), .waterfall_shade(8'd128),
        .waterfall_center(32'd32768), .waterfall_left(32'd32768), .waterfall_right(32'd65536),
        .waterfall_label0(128'd0), .waterfall_label1(128'd0), .waterfall_label2(128'd0),
        .waterfall_length0(5'd0), .waterfall_length1(5'd0), .waterfall_length2(5'd0),
        .waterfall_memory_online(1'b1), .waterfall_read_ack(1'b0),
        .waterfall_read_has_data(1'b0), .waterfall_intensity(8'd0),
        .hsync(hsync), .vsync(vsync), .active(active), .rgb(rgb)
    );

    function [15:0] crc_byte;
        input [15:0] initial_crc;
        input [7:0] value;
        reg [15:0] work;
        integer bit_number;
        begin
            work = initial_crc ^ {value, 8'h00};
            for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1)
                work = work[15] ? (work << 1) ^ 16'h1021 : work << 1;
            crc_byte = work;
        end
    endfunction

    function expected_glyph;
        input [7:0] ch;
        input integer gx, gy;
        reg [4:0] bits;
        begin
            bits = 0;
            if (ch == "A") begin
                case (gy)
                    0: bits = 5'b01110;
                    1, 2, 4, 5, 6: bits = 5'b10001;
                    3: bits = 5'b11111;
                endcase
            end else begin
                case (gy)
                    0, 3, 6: bits = 5'b11110;
                    1, 2, 4, 5: bits = 5'b10001;
                endcase
            end
            expected_glyph = gx < 5 ? bits[4-gx] : 0;
        end
    endfunction

    task send_byte;
        input [7:0] value;
        begin
            @(negedge clk); rx_data = value; rx_valid = 1;
            @(negedge clk); rx_valid = 0;
        end
    endtask

    task send_packet;
        input integer raw_length;
        input corrupt;
        begin
            crc = 16'hffff;
            for (i = 0; i < raw_length-2; i = i + 1) crc = crc_byte(crc, raw[i]);
            raw[raw_length-2] = crc[7:0] ^ corrupt;
            raw[raw_length-1] = crc[15:8];
            n = 1; code = 1; code_index = 0;
            for (i = 0; i < raw_length; i = i + 1) begin
                if (raw[i] == 0) begin
                    encoded[code_index] = code;
                    code_index = n; n = n + 1; code = 1;
                end else begin
                    encoded[n] = raw[i]; n = n + 1; code = code + 1;
                end
            end
            encoded[code_index] = code;
            send_byte(0);
            for (i = 0; i < n; i = i + 1) send_byte(encoded[i]);
            send_byte(0);
        end
    endtask

    task send_frame;
        input [7:0] character;
        input [23:0] rgb_value;
        input corrupt;
        begin
            raw[0] = 1; raw[1] = 8'h20; raw[2] = 31; raw[3] = 0;
            raw[4] = 0; raw[5] = 0;
            raw[6] = 1; raw[7] = 1; raw[8] = 1; raw[9] = 0;
            raw[10] = 0; raw[11] = 20; raw[12] = 0;
            raw[13] = 20; raw[14] = 0; raw[15] = 1;
            raw[16] = rgb_value[23:16]; raw[17] = rgb_value[15:8]; raw[18] = rgb_value[7:0];
            raw[19] = 1; raw[20] = 1; raw[21] = character;
            for (i = 22; i < 37; i = i + 1) raw[i] = 8'h20;
            send_packet(39, corrupt);
        end
    endtask

    task send_empty;
        begin
            raw[0] = 1; raw[1] = 8'h20; raw[2] = 4; raw[3] = 0;
            raw[4] = 0; raw[5] = 0; raw[6] = 1; raw[7] = 1; raw[8] = 0; raw[9] = 0;
            send_packet(12, 0);
        end
    endtask

    always @(posedge pixel_clk) begin
        px[0] <= dut.x;
        py[0] <= dut.y;
        bank_delay[0] <= bank;
        for (k = 1; k <= 10; k = k + 1) begin
            px[k] <= px[k-1];
            py[k] <= py[k-1];
            bank_delay[k] <= bank_delay[k-1];
        end
        #1;
        if (monitor && py[10] >= 20 && py[10] < 27 &&
            px[10] >= 16 && px[10] < 100) begin
            expected = 0;
            if (px[10] >= 20 && px[10] < 26)
                expected = expected_glyph(bank_delay[10] ? "A" : "B",
                                          px[10] - 20, py[10] - 20);
            reference_color = bank_delay[10] ? 24'h123456 : 24'h654321;
            if ((rgb === reference_color) !== expected || !active)
                $fatal(1, "pipeline mismatch (%0d,%0d) bank=%b rgb=%h expected=%b",
                       px[10], py[10], bank_delay[10], rgb, expected);
            if (bank_delay[10]) begin
                checks_a = checks_a + 1;
                if (expected) lit_a = lit_a + 1;
            end else begin
                checks_b = checks_b + 1;
                if (expected) lit_b = lit_b + 1;
            end
        end
        if (monitor_empty && py[10] >= 20 && py[10] < 27 &&
            px[10] >= 16 && px[10] < 100) begin
            if (rgb === 24'h123456 || rgb === 24'h654321)
                $fatal(1, "removed object is still visible");
            checks_empty = checks_empty + 1;
        end
    end

    initial begin
        repeat (6) @(negedge clk); reset = 0;
        send_frame("A", 24'h123456, 0);
        wait (request == 1);
        repeat (10) @(negedge pixel_clk);
        if (bank !== 0 || ack !== 0)
            $fatal(1, "panel committed outside VBLANK");
        wait (ack == 1);
        monitor = 1;
        wait (dut.y == 28 && dut.x == 0);
        if (checks_a < 500 || lit_a == 0 || !dut.spectrum_display_enable ||
            dut.waterfall_mode_pixel)
            $fatal(1, "audio spectrum or initial panel was not verified");
        send_frame("B", 24'h654321, 0);
        wait (request == 0);
        waterfall_toggle = 1;
        send_frame("A", 24'h123456, 1);
        while (dut.y < 120) begin
            @(negedge pixel_clk);
            if (bank !== 1 || ack !== 1)
                $fatal(1, "pending frame changed active bank before VBLANK");
        end
        wait (ack == 0);
        wait (dut.y == 28 && dut.x == 0);
        if (checks_b < 500 || lit_b == 0 || !dut.waterfall_mode_pixel)
            $fatal(1, "RF waterfall or updated panel was not verified");
        monitor = 0;
        send_empty();
        wait (request == 1);
        if (bank !== 0 || ack !== 0)
            $fatal(1, "empty configuration committed before VBLANK");
        wait (ack == 1);
        monitor_empty = 1;
        wait (dut.y == 28 && dut.x == 0);
        if (checks_empty < 500)
            $fatal(1, "empty panel was not verified");
        monitor_empty = 0;
        send_frame("A", 24'h123456, 0);
        wait (request != ack);
        wait (request == ack);
        wait (dut.y == 28 && dut.x == 0);
        send_frame("B", 24'h654321, 0);
        wait (request != ack);
        if (dut.y >= 120) $fatal(1, "test missed active display");
        send_byte(8'ha5); send_byte(1); send_byte(8'h14); send_byte(0);
        send_byte(8'h68);
        wait (clear_busy);
        if (request == ack) $fatal(1, "clear did not encounter pending panel");
        wait (!clear_busy);
        if (dut.status_panel_visible_pixel || dut.status_panel_count_pixel != 0)
            $fatal(1, "CLEAR_ALL did not clear the committed panel");
        checks_empty = 0;
        monitor_empty = 1;
        wait (dut.y == 28 && dut.x == 0);
        wait (dut.y == 28 && dut.x == 1);
        if (checks_empty < 500 || dut.status_panel_visible_pixel ||
            dut.status_panel_count_pixel != 0)
            $fatal(1, "old panel reappeared after CLEAR_ALL");
        $display("PASS: UART panel, VBLANK bank switching, HDMI pipeline, audio and RF modes");
        $finish;
    end
endmodule

`default_nettype wire
