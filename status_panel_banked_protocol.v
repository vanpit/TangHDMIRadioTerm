`default_nettype none

module status_panel_banked_protocol #(
    parameter integer CLK_HZ = 27000000
) (
    input wire clk, input wire reset,
    input wire [7:0] rx_data, input wire rx_valid,
    input wire clear_request,
    input wire pixel_ack_toggle,
    output reg clear_busy = 0,
    output reg config_toggle = 0,
    output reg visible = 0,
    output reg [4:0] object_count = 0,
    output reg write_enable = 0,
    output reg write_bank = 1,
    output reg [3:0] write_object = 0,
    output reg [4:0] write_offset = 0,
    output reg [7:0] write_data = 0,
    output reg order_write_enable = 0,
    output reg order_write_bank = 1,
    output reg [3:0] order_write_address = 0,
    output reg [3:0] order_write_data = 0,
    output reg [3:0] work_address = 0,
    input wire [87:0] work_descriptor
);
    localparam integer TIMEOUT = CLK_HZ / 10;
    localparam integer TIMEOUT_BITS = TIMEOUT > 1 ? $clog2(TIMEOUT + 1) : 1;
    localparam integer MAX_RAW = 444;
    localparam integer MAX_ENCODED = 447;

    reg ack_meta = 0, ack_sync = 0;
    reg binary_mode = 0, cobs_in_frame = 0, cobs_need_zero = 0;
    reg [7:0] cobs_remaining = 0;
    reg discard = 0, capture = 0;
    reg [9:0] encoded_count = 0, decoded_count = 0;
    reg [15:0] crc = 16'hffff, received_crc = 0, payload_length = 0;
    reg header_valid = 0, fields_valid = 0;
    reg work_visible = 0;
    reg [4:0] work_count = 0, record_number = 0, record_offset = 0;
    reg [15:0] expected_payload = 4;
    reg [15:0] used_ids = 0;
    reg [7:0] coordinate_low = 0;
    reg [4:0] text_length = 0;
    reg [3:0] post_state = 0;
    reg [4:0] pending_count = 0, pair_i = 0, pair_j = 0;
    reg [4:0] sort_scan = 0, order_pos = 0;
    reg [15:0] sorted_mask = 0;
    reg [11:0] best_x = 0;
    reg [3:0] best_index = 0;
    reg best_valid = 0;
    reg [87:0] descriptor_a = 0;
    reg pending_visible = 0;
    reg clear_published = 0;
    reg [2:0] ascii_state = 0;
    reg [7:0] ascii_left = 0;
    reg [TIMEOUT_BITS-1:0] timeout_count = 0;

    function [15:0] crc16_byte;
        input [15:0] initial_crc;
        input [7:0] value;
        reg [15:0] work;
        integer bit_number;
        begin
            work = initial_crc ^ {value, 8'h00};
            for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1)
                work = work[15] ? (work << 1) ^ 16'h1021 : work << 1;
            crc16_byte = work;
        end
    endfunction

    function [12:0] text_width;
        input [4:0] length;
        input [7:0] scale;
        reg [12:0] unit_width;
        begin
            unit_width = ({8'd0, length} << 2) + ({8'd0, length} << 1);
            case (scale)
                1: text_width = unit_width;
                2: text_width = unit_width << 1;
                3: text_width = (unit_width << 1) + unit_width;
                4: text_width = unit_width << 2;
                6: text_width = (unit_width << 2) + (unit_width << 1);
                8: text_width = unit_width << 3;
                default: text_width = 0;
            endcase
        end
    endfunction

    wire [11:0] ax = {descriptor_a[19:16], descriptor_a[15:8]};
    wire [11:0] ay = {descriptor_a[35:32], descriptor_a[31:24]};
    wire [11:0] bx = {work_descriptor[19:16], work_descriptor[15:8]};
    wire [11:0] by = {work_descriptor[35:32], work_descriptor[31:24]};
    wire [7:0] ascale = descriptor_a[47:40], bscale = work_descriptor[47:40];
    wire [12:0] aright = {1'b0, ax} + text_width(descriptor_a[84:80], ascale);
    wire [12:0] bright = {1'b0, bx} + text_width(work_descriptor[84:80], bscale);
    wire [12:0] abottom = {1'b0, ay} + ({5'd0, ascale} << 3) - {5'd0, ascale};
    wire [12:0] bbottom = {1'b0, by} + ({5'd0, bscale} << 3) - {5'd0, bscale};
    wire rectangles_overlap = descriptor_a[72] && work_descriptor[72] &&
        descriptor_a[87:80] != 0 && work_descriptor[87:80] != 0 &&
        {1'b0, ax} < bright && {1'b0, bx} < aright &&
        {1'b0, ay} < bbottom && {1'b0, by} < abottom;
    wire choose_work = !sorted_mask[sort_scan[3:0]] &&
                       (!best_valid || bx < best_x);

    task reset_packet;
        begin
            decoded_count <= 0;
            encoded_count <= 0;
            crc <= 16'hffff;
            received_crc <= 0;
            payload_length <= 0;
            header_valid <= 0;
            fields_valid <= 1;
            work_visible <= 0;
            work_count <= 0;
            record_number <= 0;
            record_offset <= 0;
            expected_payload <= 4;
            used_ids <= 0;
            coordinate_low <= 0;
            text_length <= 0;
        end
    endtask

    task process_decoded;
        input [7:0] value;
        begin
            if (decoded_count >= MAX_RAW) begin
                discard <= 1;
            end else begin
                decoded_count <= decoded_count + 1'b1;
                if (decoded_count < 6 + payload_length)
                    crc <= crc16_byte(crc, value);
                else if (decoded_count == 6 + payload_length)
                    received_crc[7:0] <= value;
                else if (decoded_count == 7 + payload_length)
                    received_crc[15:8] <= value;
                else
                    discard <= 1;

                case (decoded_count)
                    0: header_valid <= value == 1;
                    1: header_valid <= header_valid && value == 8'h20;
                    2: payload_length[7:0] <= value;
                    3: begin
                        payload_length[15:8] <= value;
                        if ({value, payload_length[7:0]} < 4 ||
                            {value, payload_length[7:0]} > 436)
                            fields_valid <= 0;
                    end
                    6: if (value != 1) fields_valid <= 0;
                    7: begin
                        if (value > 1) fields_valid <= 0;
                        work_visible <= value[0];
                    end
                    8: begin
                        if (value > 16) fields_valid <= 0;
                        work_count <= value[4:0];
                    end
                    9: if (value != 0) fields_valid <= 0;
                    default: begin end
                endcase

                if (decoded_count >= 10 && decoded_count < 6 + payload_length) begin
                    if (record_number >= 16) begin
                        fields_valid <= 0;
                    end else begin
                        if (capture && header_valid) begin
                            write_enable <= 1;
                            write_bank <= ~config_toggle;
                            write_object <= record_number[3:0];
                            write_offset <= record_offset;
                            write_data <= value;
                        end
                        case (record_offset)
                            0: begin
                                if (value > 15 || used_ids[value[3:0]])
                                    fields_valid <= 0;
                                else
                                    used_ids[value[3:0]] <= 1;
                            end
                            1, 3: coordinate_low <= value;
                            2: begin
                                if ({value, coordinate_low} > 1279) fields_valid <= 0;
                            end
                            4: begin
                                if ({value, coordinate_low} > 719) fields_valid <= 0;
                            end
                            5: begin
                                if (value != 1 && value != 2 && value != 3 &&
                                    value != 4 && value != 6 && value != 8)
                                    fields_valid <= 0;
                            end
                            9: begin
                                if (value > 1) fields_valid <= 0;
                            end
                            10: begin
                                if (value > 16) fields_valid <= 0;
                                text_length <= value[4:0];
                            end
                            default: if (record_offset >= 11 &&
                                         record_offset - 11 < text_length &&
                                         (value < 8'h20 || value > 8'h7e))
                                         fields_valid <= 0;
                        endcase
                    end
                    if (record_offset == 26) begin
                        record_offset <= 0;
                        record_number <= record_number + 1'b1;
                        expected_payload <= expected_payload + 16'd27;
                    end else
                        record_offset <= record_offset + 1'b1;
                end
            end
        end
    endtask

    always @(posedge clk) begin
        write_enable <= 0;
        order_write_enable <= 0;
        if (reset) begin
            ack_meta <= 0;
            ack_sync <= 0;
            config_toggle <= 0;
            visible <= 0;
            object_count <= 0;
            binary_mode <= 0;
            cobs_in_frame <= 0;
            cobs_need_zero <= 0;
            cobs_remaining <= 0;
            discard <= 0;
            capture <= 0;
            ascii_state <= 0;
            ascii_left <= 0;
            timeout_count <= 0;
            post_state <= 0;
            pending_count <= 0;
            pending_visible <= 0;
            clear_busy <= 0;
            clear_published <= 0;
            reset_packet();
        end else begin
            ack_meta <= pixel_ack_toggle;
            ack_sync <= ack_meta;
            case (post_state)
                1: begin
                    work_address <= pair_i[3:0];
                    post_state <= 2;
                end
                2: post_state <= 3;
                3: begin
                    descriptor_a <= work_descriptor;
                    work_address <= pair_j[3:0];
                    post_state <= 4;
                end
                4: post_state <= 5;
                5: begin
                    if (rectangles_overlap) begin
                        post_state <= 0;
                    end else if (pair_j + 1'b1 == pending_count) begin
                        if (pair_i + 2 == pending_count) begin
                            post_state <= 6;
                            sort_scan <= 0;
                            order_pos <= 0;
                            sorted_mask <= 0;
                            best_valid <= 0;
                        end else begin
                            pair_i <= pair_i + 1'b1;
                            pair_j <= pair_i + 5'd2;
                            post_state <= 1;
                        end
                    end else begin
                        pair_j <= pair_j + 1'b1;
                        post_state <= 1;
                    end
                end
                6: begin
                    work_address <= sort_scan[3:0];
                    post_state <= 7;
                end
                7: post_state <= 8;
                8: begin
                    if (choose_work) begin
                        best_x <= bx;
                        best_index <= sort_scan[3:0];
                        best_valid <= 1;
                    end
                    if (sort_scan + 1'b1 == pending_count) begin
                        order_write_enable <= 1;
                        order_write_bank <= ~config_toggle;
                        order_write_address <= order_pos[3:0];
                        order_write_data <= choose_work ? sort_scan[3:0] : best_index;
                        sorted_mask[choose_work ? sort_scan[3:0] : best_index] <= 1;
                        if (order_pos + 1'b1 == pending_count) begin
                            post_state <= 9;
                        end else begin
                            order_pos <= order_pos + 1'b1;
                            sort_scan <= 0;
                            best_valid <= 0;
                            post_state <= 6;
                        end
                    end else begin
                        sort_scan <= sort_scan + 1'b1;
                        post_state <= 6;
                    end
                end
                9: begin
                    config_toggle <= ~config_toggle;
                    visible <= pending_visible;
                    object_count <= pending_count;
                    post_state <= 0;
                end
                default: begin end
            endcase
            if (rx_valid)
                timeout_count <= 0;
            else if (binary_mode || ascii_state != 0) begin
                if (timeout_count == TIMEOUT - 1) begin
                    timeout_count <= 0;
                    binary_mode <= 0;
                    ascii_state <= 0;
                    cobs_in_frame <= 0;
                    cobs_remaining <= 0;
                    cobs_need_zero <= 0;
                    discard <= 0;
                    capture <= 0;
                    reset_packet();
                end else
                    timeout_count <= timeout_count + 1'b1;
            end else
                timeout_count <= 0;

            if (rx_valid) begin
                if (!binary_mode) begin
                    if (ascii_state == 0) begin
                        if (rx_data == 0) begin
                            binary_mode <= 1;
                            cobs_in_frame <= 0;
                            cobs_remaining <= 0;
                            cobs_need_zero <= 0;
                            discard <= 0;
                            capture <= config_toggle == ack_sync && post_state == 0 &&
                                       !clear_busy && !clear_request;
                            reset_packet();
                        end else if (rx_data == 8'ha5)
                            ascii_state <= 1;
                    end else begin
                        case (ascii_state)
                            1: ascii_state <= rx_data == 1 ? 2 : 0;
                            2: ascii_state <= 3;
                            3: begin
                                ascii_left <= rx_data;
                                if (rx_data > 68) ascii_state <= 0;
                                else ascii_state <= rx_data == 0 ? 5 : 4;
                            end
                            4: begin
                                ascii_left <= ascii_left - 1'b1;
                                if (ascii_left == 1) ascii_state <= 5;
                            end
                            5: ascii_state <= 0;
                            default: ascii_state <= 0;
                        endcase
                    end
                end else if (rx_data == 0) begin
                    if (cobs_in_frame) begin
                        if (!discard && capture && cobs_remaining == 0 &&
                            decoded_count == payload_length + 8 &&
                            header_valid && fields_valid &&
                            record_offset == 0 && record_number == work_count &&
                            expected_payload == payload_length &&
                            received_crc == crc) begin
                            pending_visible <= work_visible;
                            pending_count <= work_count;
                            if (work_count > 1) begin
                                pair_i <= 0;
                                pair_j <= 1;
                                post_state <= 1;
                            end else if (work_count == 1) begin
                                sort_scan <= 0;
                                order_pos <= 0;
                                sorted_mask <= 0;
                                best_valid <= 0;
                                post_state <= 6;
                            end else begin
                                post_state <= 9;
                            end
                        end
                        binary_mode <= 0;
                    end
                    cobs_in_frame <= 0;
                    cobs_remaining <= 0;
                    cobs_need_zero <= 0;
                    discard <= 0;
                    reset_packet();
                end else begin
                    cobs_in_frame <= 1;
                    if (encoded_count >= MAX_ENCODED)
                        discard <= 1;
                    else
                        encoded_count <= encoded_count + 1'b1;
                    if (!discard && capture && encoded_count < MAX_ENCODED) begin
                        if (cobs_remaining != 0) begin
                            process_decoded(rx_data);
                            cobs_remaining <= cobs_remaining - 1'b1;
                        end else begin
                            if (cobs_need_zero)
                                process_decoded(0);
                            cobs_need_zero <= rx_data != 255;
                            cobs_remaining <= rx_data - 1'b1;
                        end
                    end else if (cobs_remaining != 0) begin
                        cobs_remaining <= cobs_remaining - 1'b1;
                    end else begin
                        cobs_need_zero <= rx_data != 255;
                        cobs_remaining <= rx_data - 1'b1;
                    end
                end
            end
            if (clear_request) begin
                clear_busy <= 1;
                clear_published <= 0;
                post_state <= 0;
                capture <= 0;
                write_enable <= 0;
                order_write_enable <= 0;
            end else if (clear_busy) begin
                if (!clear_published && config_toggle == ack_sync) begin
                    visible <= 0;
                    object_count <= 0;
                    config_toggle <= ~config_toggle;
                    clear_published <= 1;
                end else if (clear_published && config_toggle == ack_sync) begin
                    clear_busy <= 0;
                    clear_published <= 0;
                end
            end
        end
    end
endmodule

`default_nettype wire
