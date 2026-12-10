`timescale 1ns/1ps
`default_nettype none

module spectrum_sim;
    reg clk = 0;
    always #5 clk = ~clk;

    reg [7:0] rx_data = 0;
    reg rx_valid = 0;
    reg packet_ack_toggle = 0;
    reg [0:0] read_bank = 0;
    reg config_ack_toggle = 0;
    reg clear_request = 0;
    wire clear_busy;
    wire packet_ready_toggle;
    wire packet_pending;
    wire [0:0] write_bank;
    wire [0:0] frame_write_bank;
    wire config_toggle;
    wire write_en;
    wire [10:0] write_addr;
    wire [7:0] write_data;
    wire spectrum_enable;
    wire [15:0] range_low, range_high;
    wire passband_enable, notch_enable, contour_enable;
    wire [9:0] passband_left, passband_right;
    wire [9:0] notch_position, notch_left, notch_right;
    wire [9:0] contour_position, contour_width;
    wire [127:0] width_text, shift_text, notch_text, contour_text;
    wire [4:0] width_length, shift_length, notch_text_length, contour_text_length;
    wire fresh_frame;
    reg [10:0] buffer_read_addr = 0;
    wire [7:0] buffer_read_data;

    spectrum_protocol #(.CLK_HZ(1000)) protocol (
        .clk(clk), .rx_data(rx_data), .rx_valid(rx_valid),
        .clear_request(clear_request), .clear_busy(clear_busy),
        .packet_ack_toggle(packet_ack_toggle),
        .read_bank(read_bank), .config_ack_toggle(config_ack_toggle),
        .packet_ready_toggle(packet_ready_toggle), .packet_pending(packet_pending),
        .write_bank(write_bank), .frame_write_bank(frame_write_bank),
        .config_toggle(config_toggle),
        .write_en(write_en), .write_addr(write_addr), .write_data(write_data),
        .spectrum_enable(spectrum_enable),
        .range_low(range_low), .range_high(range_high),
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
        .fresh_frame(fresh_frame)
    );

    spectrum_buffer spectrum_bram (
        .write_clk(clk), .write_en(write_en), .write_bank(frame_write_bank),
        .write_addr(write_addr), .write_data(write_data),
        .read_clk(clk), .read_bank(read_bank),
        .read_addr(buffer_read_addr), .read_data(buffer_read_data)
    );

    reg renderer_reset = 1;
    reg [11:0] x_next = 0;
    reg [11:0] y = 584;
    reg [7:0] renderer_amplitude_override = 0;
    reg renderer_use_override = 0;
    reg renderer_passband_enable = 0;
    reg renderer_notch_enable = 0;
    reg renderer_contour_enable = 0;
    reg renderer_fresh_frame = 1;
    wire [7:0] renderer_amplitude;
    reg [0:0] renderer_read_bank = 0;
    wire [10:0] renderer_read_addr;
    wire renderer_pixel_on;
    wire [23:0] renderer_rgb;
    wire [7:0] renderer_bram_data;

    spectrum_buffer renderer_bram (
        .write_clk(clk), .write_en(1'b0), .write_bank(1'b0),
        .write_addr(11'b0), .write_data(8'b0),
        .read_clk(clk), .read_bank(renderer_read_bank),
        .read_addr(renderer_read_addr), .read_data(renderer_bram_data)
    );

    assign renderer_amplitude = renderer_use_override
        ? renderer_amplitude_override : renderer_bram_data;

    spectrum_renderer renderer (
        .clk(clk), .reset(renderer_reset),
        .x_next(x_next), .y(y),
        .spectrum_left(12'd64), .spectrum_top(12'd584),
        .spectrum_height(12'd72), .spectrum_right(12'd1216),
        .grid_x0(12'd64), .grid_x05(12'd208), .grid_x1(12'd352),
        .grid_x15(12'd496), .grid_x2(12'd640), .grid_x25(12'd784),
        .grid_x3(12'd928), .grid_x35(12'd1072), .grid_x4(12'd1215),
        .grid_y0(12'd584), .grid_y1(12'd602), .grid_y2(12'd620),
        .grid_y3(12'd638), .grid_y4(12'd655),
        .spectrum_enable(1'b1),
        .spectrum_passband_enable(renderer_passband_enable),
        .passband_x_left(12'd616), .passband_x_right(12'd664),
        .spectrum_notch_enable(renderer_notch_enable),
        .notch_x(12'd640), .notch_x_left(12'd634), .notch_x_right(12'd646),
        .spectrum_contour_enable(renderer_contour_enable),
        .contour_x_left(12'd608), .contour_x_right(12'd672),
        .amplitude(renderer_amplitude), .fresh_frame(renderer_fresh_frame),
        .read_addr(renderer_read_addr),
        .pixel_on(renderer_pixel_on), .rgb(renderer_rgb)
    );

    reg [7:0] raw_data [0:1031];
    reg [7:0] encoded_data [0:1036];
    integer encoded_length;
    integer i;
    integer code_index;
    integer out_index;
    integer code_value;
    integer pixel_index;
    integer sample_index;
    integer current_address;
    integer target_offset;
    integer expected_line;
    integer previous_line;
    integer amplitude_value;
    integer seen [0:1023];
    integer active_bank;
    reg [0:0] committed_bank;
    reg [0:0] ready_before_bad_frame;
    reg [15:0] test_crc;
    reg [7:0] expected_byte;
    reg [7:0] ascii_test_payload [0:67];
    reg [7:0] ascii_test_crc;
    reg [127:0] saved_width_text;
    integer text_index;
    reg ack_injection_enabled = 0;
    integer ack_injection_index = -1;
    reg observed_config_toggle = 0;
    reg apply_active_before_edge = 0;

    always @(negedge clk) begin
        if (ack_injection_enabled && protocol.ascii_apply_active &&
            protocol.ascii_apply_index == ack_injection_index) begin
            config_ack_toggle = config_toggle;
            ack_injection_enabled = 0;
        end
    end

    always @(posedge clk) begin
        #1;
        if (config_toggle !== observed_config_toggle) begin
            if (protocol.ascii_apply_active || apply_active_before_edge)
                $fatal(1, "Configuration was published during partial A5 application");
            if (width_text !== protocol.width_text_work ||
                shift_text !== protocol.shift_text_work ||
                notch_text !== protocol.notch_text_work ||
                contour_text !== protocol.contour_text_work ||
                range_low !== protocol.range_low_work ||
                range_high !== protocol.range_high_work ||
                passband_enable !== protocol.passband_enable_work)
                $fatal(1, "Published configuration did not match one complete working state");
            observed_config_toggle = config_toggle;
        end
        apply_active_before_edge = protocol.ascii_apply_active;
    end

    function [15:0] crc16_byte;
        input [15:0] crc;
        input [7:0] value;
        reg [15:0] work;
        integer bit_number;
        begin
            work = crc ^ ({8'h00, value} << 8);
            for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1)
                work = work[15] ? ((work << 1) ^ 16'h1021) : (work << 1);
            crc16_byte = work;
        end
    endfunction

    function [7:0] crc8_byte;
        input [7:0] crc;
        input [7:0] value;
        reg [7:0] work;
        integer bit_number;
        begin
            work = crc ^ value;
            for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1)
                work = work[7] ? ((work << 1) ^ 8'h07) : (work << 1);
            crc8_byte = work;
        end
    endfunction

    function [7:0] expected_sample;
        input integer pattern;
        input integer index;
        begin
            case (pattern)
                0: expected_sample = (index * 255) / 1023;
                1: begin
                    case (index)
                        256: expected_sample = 255;
                        512: expected_sample = 192;
                        768: expected_sample = 128;
                        default: expected_sample = 0;
                    endcase
                end
                2: expected_sample = 255;
                default: expected_sample = 0;
            endcase
        end
    endfunction

    task send_byte;
        input [7:0] value;
        begin
            @(negedge clk);
            rx_data = value;
            rx_valid = 1;
            @(posedge clk);
            #1;
            @(negedge clk);
            rx_valid = 0;
        end
    endtask

    task send_uart_byte;
        input [7:0] value;
        begin
            send_byte(value);
            repeat (88) @(posedge clk);
        end
    endtask

    task send_ascii_command;
        input [7:0] command;
        input integer length;
        input integer corrupt_crc;
        integer byte_index;
        reg [7:0] frame_crc;
        begin
            frame_crc = crc8_byte(0, 8'h01);
            frame_crc = crc8_byte(frame_crc, command);
            frame_crc = crc8_byte(frame_crc, length[7:0]);
            send_uart_byte(8'hA5);
            send_uart_byte(8'h01);
            send_uart_byte(command);
            send_uart_byte(length[7:0]);
            for (byte_index = 0; byte_index < length; byte_index = byte_index + 1) begin
                frame_crc = crc8_byte(frame_crc, ascii_test_payload[byte_index]);
                send_uart_byte(ascii_test_payload[byte_index]);
            end
            send_uart_byte(frame_crc ^ (corrupt_crc ? 8'h01 : 8'h00));
            if (protocol.ascii_apply_active)
                $fatal(1, "ASCII payload application exceeded the byte interval");
        end
    endtask

    task send_ascii_command_to_apply;
        input [7:0] command;
        input integer length;
        input integer corrupt_crc;
        integer byte_index;
        reg [7:0] frame_crc;
        begin
            frame_crc = crc8_byte(0, 8'h01);
            frame_crc = crc8_byte(frame_crc, command);
            frame_crc = crc8_byte(frame_crc, length[7:0]);
            send_uart_byte(8'hA5);
            send_uart_byte(8'h01);
            send_uart_byte(command);
            send_uart_byte(length[7:0]);
            for (byte_index = 0; byte_index < length; byte_index = byte_index + 1) begin
                frame_crc = crc8_byte(frame_crc, ascii_test_payload[byte_index]);
                send_uart_byte(ascii_test_payload[byte_index]);
            end
            send_byte(frame_crc ^ (corrupt_crc ? 8'h01 : 8'h00));
        end
    endtask

    task set_range_payload;
        input [15:0] low_value;
        input [15:0] high_value;
        begin
            ascii_test_payload[0] = low_value[7:0];
            ascii_test_payload[1] = low_value[15:8];
            ascii_test_payload[2] = high_value[7:0];
            ascii_test_payload[3] = high_value[15:8];
        end
    endtask

    task run_apply_ack_case;
        input integer ack_index;
        input integer ack_after_apply;
        input [7:0] text_tag;
        integer wait_cycles;
        reg [15:0] expected_low;
        reg [15:0] expected_high;
        begin
            expected_low = 16'h3000 + text_tag;
            expected_high = 16'h5000 + text_tag;

            set_range_payload(16'h1111, 16'h2222);
            send_ascii_command(8'h0B, 4, 0);
            if (!protocol.config_inflight || protocol.config_pending)
                $fatal(1, "Test setup did not publish its in-flight configuration");

            set_range_payload(expected_low, expected_high);
            send_ascii_command(8'h0B, 4, 0);
            if (!protocol.config_inflight || !protocol.config_pending)
                $fatal(1, "Test setup did not queue a newer complete configuration");

            prepare_text_command(text_tag, 16, 16, 16, 16);
            if (!ack_after_apply) begin
                ack_injection_index = ack_index;
                ack_injection_enabled = 1;
            end
            send_ascii_command_to_apply(8'h0F, 68, 0);

            if (ack_after_apply) begin
                while (protocol.ascii_apply_active) @(negedge clk);
                config_ack_toggle = config_toggle;
            end else begin
                for (wait_cycles = 0;
                     wait_cycles < 100 && ack_injection_enabled;
                     wait_cycles = wait_cycles + 1)
                    @(negedge clk);
                if (ack_injection_enabled)
                    $fatal(1, "ACK was not injected at the requested apply index");
            end

            for (wait_cycles = 0;
                 wait_cycles < 200 &&
                    (width_text[127 -: 8] !== text_tag ||
                     protocol.config_inflight == 0);
                 wait_cycles = wait_cycles + 1) begin
                @(posedge clk);
                #1;
            end
            if (width_text[127 -: 8] !== text_tag ||
                width_text[7:0] !== text_tag + 8'd15 ||
                width_length !== 16 || range_low !== expected_low ||
                range_high !== expected_high || !protocol.config_inflight ||
                protocol.config_pending || protocol.ascii_apply_active)
                $fatal(1, "Latest complete state was not published after ACK/apply race");

            acknowledge_config;
            if (protocol.config_inflight || protocol.config_pending)
                $fatal(1, "ACK/apply race did not settle to an idle mailbox");
        end
    endtask

    task prepare_text_command;
        input [7:0] tag;
        input [7:0] width_chars;
        input [7:0] shift_chars;
        input [7:0] notch_chars;
        input [7:0] contour_chars;
        integer char_index;
        begin
            ascii_test_payload[0] = width_chars;
            ascii_test_payload[17] = shift_chars;
            ascii_test_payload[34] = notch_chars;
            ascii_test_payload[51] = contour_chars;
            for (char_index = 0; char_index < 16; char_index = char_index + 1) begin
                ascii_test_payload[1 + char_index] = tag + char_index;
                ascii_test_payload[18 + char_index] = tag + 8'h20 + char_index;
                ascii_test_payload[35 + char_index] = tag + 8'h40 + char_index;
                ascii_test_payload[52 + char_index] = tag + 8'h60 + char_index;
            end
        end
    endtask

    task acknowledge_config;
        begin
            repeat (3) @(posedge clk);
            @(negedge clk);
            config_ack_toggle = config_toggle;
            repeat (4) @(posedge clk);
            #1;
        end
    endtask

    task prepare_packet;
        input integer pattern;
        input integer sequence_number;
        input integer corrupt_crc;
        integer byte_index;
        begin
            raw_data[0] = 8'h01;
            raw_data[1] = 8'h01;
            raw_data[2] = 8'h00;
            raw_data[3] = 8'h04;
            raw_data[4] = sequence_number[7:0];
            raw_data[5] = sequence_number[15:8];
            for (byte_index = 0; byte_index < 1024; byte_index = byte_index + 1)
                raw_data[6 + byte_index] = expected_sample(pattern, byte_index);

            test_crc = 16'hffff;
            for (byte_index = 0; byte_index < 1030; byte_index = byte_index + 1)
                test_crc = crc16_byte(test_crc, raw_data[byte_index]);
            raw_data[1030] = test_crc[7:0];
            raw_data[1031] = test_crc[15:8] ^ (corrupt_crc ? 8'h01 : 8'h00);

            code_index = 0;
            out_index = 1;
            code_value = 1;
            encoded_data[0] = 0;
            for (byte_index = 0; byte_index < 1032; byte_index = byte_index + 1) begin
                if (raw_data[byte_index] == 0) begin
                    encoded_data[code_index] = code_value[7:0];
                    code_index = out_index;
                    out_index = out_index + 1;
                    code_value = 1;
                end else begin
                    encoded_data[out_index] = raw_data[byte_index];
                    out_index = out_index + 1;
                    code_value = code_value + 1;
                    if (code_value == 255) begin
                        encoded_data[code_index] = 8'hff;
                        code_index = out_index;
                        out_index = out_index + 1;
                        code_value = 1;
                    end
                end
            end
            encoded_data[code_index] = code_value[7:0];
            encoded_length = out_index;
        end
    endtask

    task send_prepared_packet;
        integer byte_index;
        begin
            send_byte(0);
            for (byte_index = 0; byte_index < encoded_length; byte_index = byte_index + 1)
                send_byte(encoded_data[byte_index]);
            send_byte(0);
        end
    endtask

    task await_packet;
        integer wait_cycles;
        begin
            wait_cycles = 0;
            while (!packet_pending && wait_cycles < 100) begin
                @(posedge clk);
                wait_cycles = wait_cycles + 1;
            end
            if (!packet_pending)
                $fatal(1, "Timed out waiting for a valid spectrum packet");
        end
    endtask

    task acknowledge_packet;
        input [0:0] bank;
        begin
            @(negedge clk);
            read_bank = bank;
            packet_ack_toggle = packet_ready_toggle;
            repeat (8) @(posedge clk);
            #1;
            if (packet_pending)
                $fatal(1, "Packet pending did not clear after the synchronized ACK");
        end
    endtask

    task verify_active_buffer;
        input integer pattern;
        integer address;
        begin
            for (address = 0; address < 1024; address = address + 1) begin
                @(negedge clk);
                buffer_read_addr = address;
                @(posedge clk);
                #1;
                expected_byte = expected_sample(pattern, address);
                if (buffer_read_data !== expected_byte)
                    $fatal(1, "BRAM sample %0d was %0d; expected %0d",
                           address, buffer_read_data, expected_byte);
            end
        end
    endtask

    task reset_renderer;
        begin
            @(negedge clk);
            renderer_reset = 1;
            repeat (2) @(posedge clk);
            @(negedge clk);
            renderer_reset = 0;
        end
    endtask

    task check_waveform_peak;
        input integer index;
        input integer amplitude;
        integer offset;
        integer scan;
        integer line_y;
        integer hit;
        begin
            offset = (index * 9 + 7) / 8;
            line_y = 655 - ((amplitude * 72) >> 8);
            y = line_y;
            x_next = 0;
            renderer_use_override = 0;
            reset_renderer;
            hit = 0;
            for (scan = 0; scan < 1152; scan = scan + 1) begin
                @(negedge clk);
                x_next = 64 + scan;
                @(posedge clk);
                #1;
                if (scan == offset + 2) begin
                    if (renderer_rgb !== 24'h8FDFFF)
                        $fatal(1, "Peak at sample %0d (amp %0d) was not rendered at x=%0d y=%0d: %h",
                               index, amplitude, 64 + offset, line_y, renderer_rgb);
                    hit = 1;
                end
            end
            if (!hit)
                $fatal(1, "Peak sample %0d was outside the graph scan", index);
        end
    endtask

    task check_renderer_pixel;
        input [11:0] check_x;
        input [11:0] check_y;
        input expected_on;
        input [23:0] expected_rgb;
        begin
            @(negedge clk);
            x_next = check_x;
            y = check_y;
            repeat (4) @(posedge clk);
            #1;
            if (renderer_pixel_on !== expected_on || renderer_rgb !== expected_rgb)
                $fatal(1, "Pixel (%0d,%0d): on=%b rgb=%h; expected on=%b rgb=%h",
                       check_x, check_y, renderer_pixel_on, renderer_rgb,
                       expected_on, expected_rgb);
        end
    endtask

    initial begin
        repeat (4) @(posedge clk);
        for (i = 0; i < 1024; i = i + 1)
            seen[i] = 0;
        repeat (4) @(posedge clk);

        prepare_packet(0, 1, 0);
        send_prepared_packet;
        await_packet;
        committed_bank = frame_write_bank;
        acknowledge_packet(committed_bank);
        if (read_bank !== 1'b1 || write_bank !== 1'b0)
            $fatal(1, "Ping-pong bank roles did not advance after the first commit");
        verify_active_buffer(0);

        prepare_packet(1, 2, 0);
        send_prepared_packet;
        await_packet;
        committed_bank = frame_write_bank;

        // Start another valid frame while the previous commit is awaiting ACK.
        // Its rejection decision must remain latched even when the ACK arrives.
        prepare_packet(2, 3, 0);
        send_byte(0);
        send_byte(encoded_data[0]);
        if (protocol.frame_accept)
            $fatal(1, "A second frame was accepted while a prior buffer was pending");
        ready_before_bad_frame = packet_ready_toggle;
        acknowledge_packet(committed_bank);
        for (i = 1; i < encoded_length; i = i + 1)
            send_byte(encoded_data[i]);
        send_byte(0);
        repeat (8) @(posedge clk);
        if (packet_ready_toggle !== ready_before_bad_frame)
            $fatal(1, "ACK during an in-flight rejected frame caused an incomplete commit");
        verify_active_buffer(1);

        prepare_packet(1, 4, 0);
        send_prepared_packet;
        await_packet;
        committed_bank = frame_write_bank;
        acknowledge_packet(committed_bank);
        verify_active_buffer(1);

        prepare_packet(2, 5, 0);
        send_prepared_packet;
        await_packet;
        committed_bank = frame_write_bank;
        acknowledge_packet(committed_bank);
        verify_active_buffer(2);

        prepare_packet(3, 6, 0);
        send_prepared_packet;
        await_packet;
        committed_bank = frame_write_bank;
        acknowledge_packet(committed_bank);
        verify_active_buffer(3);

        // CRC failures and incomplete final COBS blocks must not commit.
        ready_before_bad_frame = packet_ready_toggle;
        prepare_packet(2, 7, 1);
        send_prepared_packet;
        repeat (4) @(posedge clk);
        if (packet_pending || packet_ready_toggle !== ready_before_bad_frame)
            $fatal(1, "Bad CRC packet was committed");

        send_byte(0);
        send_byte(8'd5);
        send_byte(8'd1);
        send_byte(8'd2);
        send_byte(8'd3);
        send_byte(0);
        if (packet_pending || packet_ready_toggle !== ready_before_bad_frame)
            $fatal(1, "Incomplete COBS block was committed");

        // A delimiter without a COBS body must also time out back to ASCII.
        send_byte(0);
        repeat (110) @(posedge clk);
        #1;
        if (protocol.binary_mode)
            $fatal(1, "A lone start delimiter did not time out");

        // Exercise the fixed 1152-pixel to 1024-sample mapping.
        renderer_use_override = 1;
        previous_line = 655;
        for (amplitude_value = 0; amplitude_value < 256; amplitude_value = amplitude_value + 1) begin
            renderer_amplitude_override = amplitude_value;
            expected_line = 655 - ((amplitude_value * 72) >> 8);
            if (expected_line > previous_line)
                $fatal(1, "Amplitude mapping was not monotonic at %0d", amplitude_value);
            y = expected_line;
            x_next = 64;
            reset_renderer;
            repeat (5) @(posedge clk);
            #1;
            if (renderer_rgb !== 24'h8FDFFF)
                $fatal(1, "Amplitude %0d did not cover expected graph row %0d",
                       amplitude_value, expected_line);
            previous_line = expected_line;
        end
        if (previous_line != 584)
            $fatal(1, "Full-scale amplitude did not reach the top graph row");

        // Verify every address and ensure the sequence is ordered and complete.
        renderer_use_override = 0;
        reset_renderer;
        for (pixel_index = 0; pixel_index < 1152; pixel_index = pixel_index + 1) begin
            @(negedge clk);
            x_next = 64 + pixel_index;
            #1;
            current_address = renderer_read_addr;
            expected_line = (pixel_index * 1024) / 1152;
            if (current_address != expected_line)
                $fatal(1, "Pixel %0d requested sample %0d; expected %0d",
                       pixel_index, current_address, expected_line);
            seen[current_address] = seen[current_address] + 1;
            @(posedge clk);
        end
        for (sample_index = 0; sample_index < 1024; sample_index = sample_index + 1)
            if (seen[sample_index] == 0)
                $fatal(1, "Spectrum sample %0d was never read", sample_index);

        // Three distinct peaks, full-scale and zero-amplitude frames.
        for (i = 0; i < 1024; i = i + 1)
            renderer_bram.memory[i] = expected_sample(1, i);
        check_waveform_peak(256, 255);
        check_waveform_peak(512, 192);
        check_waveform_peak(768, 128);

        for (i = 0; i < 1024; i = i + 1)
            renderer_bram.memory[i] = 255;
        check_waveform_peak(0, 255);
        for (i = 0; i < 1024; i = i + 1)
            renderer_bram.memory[i] = 0;
        check_waveform_peak(0, 0);

        // Contour stripes remain visible over graph and passband backgrounds
        // without obscuring notch markers, the spectrum trace or passband edges.
        renderer_use_override = 1;
        renderer_amplitude_override = 128;
        renderer_contour_enable = 1;
        renderer_passband_enable = 1;
        renderer_notch_enable = 1;
        reset_renderer;
        check_renderer_pixel(600, 610, 1, 24'h020508);
        check_renderer_pixel(608, 610, 1, 24'h3AABC0);
        check_renderer_pixel(624, 610, 1, 24'h3AABC0);
        check_renderer_pixel(624, 625, 1, 24'h3AABC0);
        check_renderer_pixel(625, 610, 1, 24'h164D36);
        check_renderer_pixel(616, 610, 1, 24'h48CC82);
        check_renderer_pixel(640, 610, 1, 24'hFF3030);
        check_renderer_pixel(640, 619, 1, 24'hFF3030);
        check_renderer_pixel(634, 610, 1, 24'hFF3030);
        check_renderer_pixel(646, 610, 1, 24'hFF3030);
        check_renderer_pixel(624, 619, 1, 24'h8FDFFF);
        check_renderer_pixel(672, 610, 1, 24'h020508);
        check_renderer_pixel(608, 583, 0, 24'h000000);
        renderer_notch_enable = 0;
        check_renderer_pixel(640, 610, 1, 24'h3AABC0);
        renderer_fresh_frame = 0;
        check_renderer_pixel(624, 619, 1, 24'h3AABC0);
        renderer_contour_enable = 0;
        check_renderer_pixel(624, 610, 1, 24'h164D36);
        renderer_fresh_frame = 1;
        check_renderer_pixel(624, 625, 1, 24'h206C65);
        check_renderer_pixel(640, 610, 1, 24'h315249);
        renderer_passband_enable = 0;
        check_renderer_pixel(608, 610, 1, 24'h020508);
        renderer_use_override = 0;

        ascii_test_payload[0] = 8'h34;
        ascii_test_payload[1] = 8'h12;
        ascii_test_payload[2] = 8'h78;
        ascii_test_payload[3] = 8'h56;
        send_ascii_command(8'h0B, 4, 0);
        if (range_low !== 16'h1234 || range_high !== 16'h5678)
            $fatal(1, "Sequentially read command payload was byte-swapped or incomplete");
        acknowledge_config;

        prepare_text_command(8'h41, 0, 1, 16, 16);
        send_ascii_command(8'h0F, 68, 0);
        if (width_length !== 0 || shift_length !== 1 ||
            notch_text_length !== 16 || contour_text_length !== 16 ||
            width_text[127 -: 8] !== 8'h41 ||
            width_text[127 - 15*8 -: 8] !== 8'h50 ||
            contour_text[127 - 15*8 -: 8] !== 8'hb0)
            $fatal(1, "Text payload copy lost its first/last character or length");
        acknowledge_config;

        prepare_text_command(8'h51, 17, 1, 1, 1);
        saved_width_text = width_text;
        ascii_test_crc = config_toggle;
        send_ascii_command(8'h0F, 68, 0);
        if (width_text !== saved_width_text || config_toggle !== ascii_test_crc)
            $fatal(1, "Text lengths greater than 16 were not rejected atomically");

        prepare_text_command(8'h61, 1, 1, 1, 1);
        send_ascii_command(8'h0F, 68, 1);
        if (width_text !== saved_width_text || config_toggle !== ascii_test_crc)
            $fatal(1, "Bad CRC text command changed the published configuration");

        prepare_text_command(8'h71, 16, 16, 16, 16);
        send_ascii_command(8'h0F, 68, 0);
        if (width_length !== 16 || shift_length !== 16 ||
            notch_text_length !== 16 || contour_text_length !== 16 ||
            width_text[127 -: 8] !== 8'h71 ||
            shift_text[127 - 15*8 -: 8] !== 8'ha0)
            $fatal(1, "Later text command mismatch: lengths=%0d/%0d/%0d/%0d first=%h last_shift=%h",
                   width_length, shift_length, notch_text_length,
                   contour_text_length, width_text[127 -: 8],
                   shift_text[127 - 15*8 -: 8]);
        acknowledge_config;

        prepare_text_command(8'h31, 1, 0, 1, 0);
        send_ascii_command(8'h0F, 68, 0);
        if (width_length !== 1 || shift_length !== 0 ||
            notch_text_length !== 1 || contour_text_length !== 0)
            $fatal(1, "Zero- and one-character values were not preserved");
        acknowledge_config;

        prepare_text_command(8'h81, 16, 16, 16, 16);
        send_ascii_command(8'h0F, 68, 0);
        prepare_text_command(8'h91, 1, 0, 1, 0);
        send_ascii_command(8'h0F, 68, 0);
        if (width_text[127 -: 8] !== 8'h81 ||
            width_length !== 16)
            $fatal(1, "A later text frame changed the published mailbox before ACK");
        acknowledge_config;
        if (width_text[127 -: 8] !== 8'h91 ||
            width_length !== 1 || shift_length !== 0 ||
            notch_text_length !== 1 || contour_text_length !== 0)
            $fatal(1, "Consecutive text frames were not coalesced after ACK");
        acknowledge_config;

        ascii_test_payload[0] = 8'h34;
        ascii_test_payload[1] = 8'h12;
        ascii_test_payload[2] = 8'h78;
        ascii_test_payload[3] = 8'h56;
        send_ascii_command(8'h0B, 4, 0);
        if (range_low !== 16'h1234 || range_high !== 16'h5678)
            $fatal(1, "Initial mailbox configuration was not published");

        ascii_test_payload[0] = 8'hbc;
        ascii_test_payload[1] = 8'h9a;
        ascii_test_payload[2] = 8'hf0;
        ascii_test_payload[3] = 8'hde;
        send_ascii_command(8'h0B, 4, 0);
        ascii_test_payload[0] = 1;
        ascii_test_payload[1] = 8'h23;
        ascii_test_payload[2] = 1;
        ascii_test_payload[3] = 8'h56;
        ascii_test_payload[4] = 2;
        send_ascii_command(8'h0C, 5, 0);
        if (range_low !== 16'h1234 || range_high !== 16'h5678 ||
            passband_enable !== 0)
            $fatal(1, "Published configuration changed before its CDC ACK");
        acknowledge_config;
        if (range_low !== 16'h9abc || range_high !== 16'hdef0 ||
            !passband_enable || passband_left !== 10'h123 ||
            passband_right !== 10'h256)
            $fatal(1, "ACK coalescing mismatch: range=%h/%h pass=%b %h-%h",
                   range_low, range_high, passband_enable,
                   passband_left, passband_right);
        acknowledge_config;

        run_apply_ack_case(0, 0, 8'hA0);
        run_apply_ack_case(30, 0, 8'hB0);
        // ACK synchronization releases inflight at index 66; the old publisher
        // then collided with the final payload byte at index 67.
        run_apply_ack_case(64, 0, 8'hC0);
        run_apply_ack_case(65, 0, 8'hD0);
        run_apply_ack_case(0, 1, 8'hE0);

        ascii_test_payload[0] = 1;
        send_ascii_command(8'h0A, 1, 0);
        if (!spectrum_enable) $fatal(1, "spectrum setup failed");
        prepare_packet(1, 42, 0);
        send_prepared_packet();
        await_packet();
        if (!fresh_frame) $fatal(1, "spectrum frame setup failed");
        @(negedge clk); clear_request = 1;
        @(negedge clk); clear_request = 0;
        repeat (5) @(negedge clk);
        if (!clear_busy || fresh_frame || !spectrum_enable)
            $fatal(1, "clear changed an unacknowledged snapshot or lost the request");
        acknowledge_config();
        repeat (8) @(negedge clk);
        if (spectrum_enable || passband_enable || notch_enable || contour_enable ||
            width_length || shift_length || notch_text_length || contour_text_length)
            $fatal(1, "cleared spectrum configuration not published");
        acknowledge_config();
        repeat (8) @(negedge clk);
        if (!clear_busy) $fatal(1, "clear completed before old packet ACK");
        acknowledge_packet(frame_write_bank);
        repeat (8) @(negedge clk);
        if (clear_busy || fresh_frame)
            $fatal(1, "old spectrum packet survived clear");
        $display("PASS: spectrum buffer, COBS/A5 integrity, ACK/apply races and configuration coalescing");
        $finish;
    end
endmodule

`default_nettype wire
