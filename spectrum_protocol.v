`default_nettype none

module spectrum_protocol #(
    parameter CLK_HZ = 27000000
) (
    input wire clk,
    input wire [7:0] rx_data,
    input wire rx_valid,
    input wire packet_ack_toggle,
    input wire [0:0] read_bank,
    input wire config_ack_toggle,
    output reg packet_ready_toggle = 0,
    output reg packet_pending = 0,
    output reg [0:0] write_bank = 1,
    output reg [0:0] frame_write_bank = 1,
    output reg config_toggle = 0,
    output reg write_en = 0,
    output reg [10:0] write_addr = 0,
    output reg [7:0] write_data = 0,
    output reg spectrum_enable = 0,
    output reg [15:0] range_low = 0,
    output reg [15:0] range_high = 4000,
    output reg passband_enable = 0,
    output reg [9:0] passband_left = 0,
    output reg [9:0] passband_right = 1023,
    output reg notch_enable = 0,
    output reg [9:0] notch_position = 512,
    output reg [9:0] notch_left = 508,
    output reg [9:0] notch_right = 516,
    output reg contour_enable = 0,
    output reg [9:0] contour_position = 512,
    output reg [9:0] contour_width = 64,
    output reg [127:0] width_text = {16{8'h20}},
    output reg [4:0] width_length = 0,
    output reg [127:0] shift_text = {16{8'h20}},
    output reg [4:0] shift_length = 0,
    output reg [127:0] notch_text = {16{8'h20}},
    output reg [4:0] notch_text_length = 0,
    output reg [127:0] contour_text = {16{8'h20}},
    output reg [4:0] contour_text_length = 0,
    output reg fresh_frame = 0
);
    localparam integer DATA_TIMEOUT = CLK_HZ;
    localparam [31:0] TIMEOUT_COUNT = DATA_TIMEOUT;
    localparam [31:0] RX_TIMEOUT_COUNT = CLK_HZ / 10;
    localparam [10:0] MAX_DECODED_BYTES = 1032;
    localparam [10:0] MAX_ENCODED_BYTES = 1037;

    reg binary_mode = 0;
    reg cobs_in_frame = 0;
    reg cobs_need_zero = 0;
    reg [7:0] cobs_code_remaining = 0;
    reg [10:0] decoded_count = 0;
    reg [10:0] encoded_count = 0;
    reg cobs_discard = 0;
    reg frame_accept = 0;
    reg [10:0] samples_written = 0;
    reg [15:0] crc16 = 16'hffff;
    reg [15:0] received_crc = 0;
    reg [15:0] payload_length = 0;
    reg [10:0] payload_index = 0;
    reg packet_valid_header = 0;

    reg ascii_mode = 0;
    reg [2:0] ascii_state = 0;
    reg [7:0] ascii_command = 0;
    reg [7:0] ascii_length = 0;
    reg [6:0] ascii_index = 0;
    reg [7:0] ascii_payload [0:67];
    reg [7:0] ascii_crc = 0;
    reg [7:0] ascii_crc_calc = 0;
    reg packet_ack_sync0 = 0;
    reg packet_ack_sync1 = 0;
    reg [31:0] timeout_count = 0;
    reg [31:0] rx_timeout_count = 0;
    reg read_bank_meta = 0;
    reg read_bank_sync = 0;
    reg config_ack_meta = 0;
    reg config_ack_sync = 0;
    reg config_pending = 0;

    function [15:0] crc16_byte;
        input [15:0] crc;
        input [7:0] value;
        reg [15:0] work;
        integer bit_number;
        begin
            work = crc ^ ({8'h00, value} << 8);
            for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1) begin
                work = work[15] ? ((work << 1) ^ 16'h1021) : (work << 1);
            end
            crc16_byte = work;
        end
    endfunction

    function [7:0] ascii_crc_next;
        input [7:0] crc;
        input [7:0] value;
        reg [7:0] work;
        integer bit_number;
        begin
            work = crc ^ value;
            for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1)
                work = work[7] ? ((work << 1) ^ 8'h07) : (work << 1);
            ascii_crc_next = work;
        end
    endfunction

    task reset_decoded;
        begin
            decoded_count <= 0;
            crc16 <= 16'hffff;
            received_crc <= 0;
            payload_length <= 0;
            payload_index <= 0;
            packet_valid_header <= 0;
        end
    endtask

    task process_decoded;
        input [7:0] value;
        begin
            if (decoded_count >= MAX_DECODED_BYTES) begin
                cobs_discard <= 1;
            end else if (decoded_count == 0) begin
                packet_valid_header <= (value == 8'h01);
            end else if (decoded_count == 1) begin
                packet_valid_header <= packet_valid_header && (value == 8'h01);
            end else if (decoded_count == 2) begin
                payload_length[7:0] <= value;
            end else if (decoded_count == 3) begin
                payload_length[15:8] <= value;
                packet_valid_header <= packet_valid_header &&
                    ({value, payload_length[7:0]} == 16'd1024);
            end

            if (decoded_count < 1030 && decoded_count < MAX_DECODED_BYTES) begin
                crc16 <= crc16_byte(crc16, value);
                if (decoded_count >= 6 && decoded_count < 1030 &&
                    frame_accept) begin
                    write_en <= 1;
                    write_addr <= payload_index[10:0];
                    write_data <= value;
                    payload_index <= payload_index + 1'b1;
                    samples_written <= samples_written + 1'b1;
                end
            end else if (decoded_count == 1030 && decoded_count < MAX_DECODED_BYTES) begin
                received_crc[7:0] <= value;
            end else if (decoded_count == 1031 && decoded_count < MAX_DECODED_BYTES) begin
                received_crc[15:8] <= value;
            end
            if (decoded_count < MAX_DECODED_BYTES)
                decoded_count <= decoded_count + 1'b1;
        end
    endtask

    task reset_ascii;
        begin
            ascii_mode <= 0;
            ascii_state <= 0;
            ascii_index <= 0;
        end
    endtask

    integer ti;
    always @(posedge clk) begin
        write_en <= 0;
        packet_ack_sync0 <= packet_ack_toggle;
        packet_ack_sync1 <= packet_ack_sync0;
        read_bank_meta <= read_bank;
        read_bank_sync <= read_bank_meta;
        config_ack_meta <= config_ack_toggle;
        config_ack_sync <= config_ack_meta;
        if (config_pending && config_ack_sync == config_toggle) begin
            config_toggle <= ~config_toggle;
            config_pending <= 0;
        end
        if (rx_valid) begin
            rx_timeout_count <= 0;
        end else if (ascii_mode || binary_mode) begin
            if (rx_timeout_count >= RX_TIMEOUT_COUNT - 1'b1) begin
                rx_timeout_count <= 0;
                binary_mode <= 0;
                cobs_in_frame <= 0;
                cobs_need_zero <= 0;
                cobs_code_remaining <= 0;
                encoded_count <= 0;
                cobs_discard <= 0;
                frame_accept <= 0;
                samples_written <= 0;
                reset_decoded();
                reset_ascii();
            end else begin
                rx_timeout_count <= rx_timeout_count + 1'b1;
            end
        end else begin
            rx_timeout_count <= 0;
        end
        if (packet_pending && packet_ack_sync1 == packet_ready_toggle) begin
            packet_pending <= 0;
            write_bank <= !write_bank;
        end

        if (timeout_count == TIMEOUT_COUNT) begin
            fresh_frame <= 0;
        end else begin
            timeout_count <= timeout_count + 1'b1;
        end

        if (rx_valid) begin
            if (!binary_mode) begin
                if (rx_data == 0 && !ascii_mode) begin
                    binary_mode <= 1;
                    cobs_in_frame <= 0;
                    cobs_need_zero <= 0;
                    cobs_code_remaining <= 0;
                    encoded_count <= 0;
                    cobs_discard <= 0;
                    frame_accept <= 0;
                    samples_written <= 0;
                    reset_decoded();
                    reset_ascii();
                end else begin
                    // Existing A5 binary frame parser and new ASCII A5 commands.
                    if (!ascii_mode) begin
                        if (rx_data == 8'hA5) begin
                            ascii_mode <= 1;
                            ascii_state <= 1;
                            ascii_crc_calc <= 0;
                        end
                    end else begin
                        case (ascii_state)
                            0: begin
                                if (rx_data == 8'hA5) begin
                                    ascii_mode <= 1;
                                    ascii_state <= 1;
                                    ascii_crc_calc <= 0;
                                end
                            end
                            1: begin
                                if (rx_data == 8'h01) begin
                                    ascii_crc_calc <= ascii_crc_next(ascii_crc_calc, rx_data);
                                    ascii_state <= 2;
                                end else
                                    reset_ascii();
                            end
                            2: begin
                                ascii_command <= rx_data;
                                ascii_crc_calc <= ascii_crc_next(ascii_crc_calc, rx_data);
                                ascii_state <= 3;
                            end
                            3: begin
                                ascii_length <= rx_data;
                                ascii_index <= 0;
                                ascii_crc_calc <= ascii_crc_next(ascii_crc_calc, rx_data);
                                if (rx_data <= 68)
                                    ascii_state <= (rx_data == 0) ? 4 : 5;
                                else
                                    reset_ascii();
                            end
                            4: begin
                                ascii_crc <= rx_data;
                                if (rx_data == ascii_crc_calc) begin
                                    case (ascii_command)
                                        8'h0A: if (ascii_length == 1) begin
                                            spectrum_enable <= ascii_payload[0][0];
                                            config_pending <= 1;
                                        end
                                        8'h0B: if (ascii_length == 4) begin
                                            range_low <= {ascii_payload[1], ascii_payload[0]};
                                            range_high <= {ascii_payload[3], ascii_payload[2]};
                                            config_pending <= 1;
                                        end
                                        8'h0C: if (ascii_length == 5) begin
                                            passband_enable <= ascii_payload[0][0];
                                            passband_left <= {ascii_payload[2][1:0], ascii_payload[1]};
                                            passband_right <= {ascii_payload[4][1:0], ascii_payload[3]};
                                            config_pending <= 1;
                                        end
                                        8'h0D: if (ascii_length == 5) begin
                                            notch_enable <= ascii_payload[0][0];
                                            notch_position <= {ascii_payload[2][1:0], ascii_payload[1]};
                                            notch_left <= {ascii_payload[2][1:0], ascii_payload[1]};
                                            notch_right <= {ascii_payload[4][1:0], ascii_payload[3]};
                                            config_pending <= 1;
                                        end
                                        8'h0E: if (ascii_length == 5) begin
                                            contour_enable <= ascii_payload[0][0];
                                            contour_position <= {ascii_payload[2][1:0], ascii_payload[1]};
                                            contour_width <= {ascii_payload[4][1:0], ascii_payload[3]};
                                            config_pending <= 1;
                                        end
                                        8'h0F: if (ascii_length == 68) begin
                                            for (ti = 0; ti < 16; ti = ti + 1) begin
                                                width_text[127-ti*8-:8] <= ascii_payload[1+ti];
                                                shift_text[127-ti*8-:8] <= ascii_payload[18+ti];
                                                notch_text[127-ti*8-:8] <= ascii_payload[35+ti];
                                                contour_text[127-ti*8-:8] <= ascii_payload[52+ti];
                                            end
                                            width_length <= ascii_payload[0][4:0];
                                            shift_length <= ascii_payload[17][4:0];
                                            notch_text_length <= ascii_payload[34][4:0];
                                            contour_text_length <= ascii_payload[51][4:0];
                                            config_pending <= 1;
                                        end
                                        default: ;
                                    endcase
                                end
                                reset_ascii();
                            end
                            5: begin
                                ascii_payload[ascii_index] <= rx_data;
                                ascii_crc_calc <= ascii_crc_next(ascii_crc_calc, rx_data);
                                if (ascii_index + 1 == ascii_length)
                                    ascii_state <= 4;
                                else
                                    ascii_index <= ascii_index + 1'b1;
                            end
                            default: reset_ascii();
                        endcase
                    end
                end
            end else begin
                if (rx_data == 0) begin
                    if (cobs_in_frame) begin
                        if (!cobs_discard && frame_accept &&
                            cobs_code_remaining == 0 &&
                            decoded_count == MAX_DECODED_BYTES &&
                            packet_valid_header &&
                            payload_length == 1024 &&
                            samples_written == 1024 &&
                            received_crc == crc16)
                            begin
                                packet_pending <= 1;
                                packet_ready_toggle <= !packet_ready_toggle;
                                fresh_frame <= 1;
                                timeout_count <= 0;
                            end
                        binary_mode <= 0;
                        frame_accept <= 0;
                        samples_written <= 0;
                    end else begin
                        binary_mode <= 1;
                    end
                    cobs_in_frame <= 0;
                    cobs_need_zero <= 0;
                    cobs_code_remaining <= 0;
                    encoded_count <= 0;
                    cobs_discard <= 0;
                    reset_decoded();
                end else begin
                    if (!cobs_in_frame) begin
                        frame_accept <= !packet_pending &&
                                        (write_bank != read_bank_sync);
                        frame_write_bank <= write_bank;
                        samples_written <= 0;
                    end
                    cobs_in_frame <= 1;
                    if (encoded_count >= MAX_ENCODED_BYTES) begin
                        cobs_discard <= 1;
                    end
                    if (encoded_count < MAX_ENCODED_BYTES)
                        encoded_count <= encoded_count + 1'b1;
                    if (!cobs_discard && encoded_count < MAX_ENCODED_BYTES) begin
                        if (cobs_code_remaining != 0) begin
                            process_decoded(rx_data);
                            cobs_code_remaining <= cobs_code_remaining - 1'b1;
                        end else begin
                            if (cobs_need_zero)
                                process_decoded(0);
                            cobs_need_zero <= (rx_data != 255);
                            cobs_code_remaining <= rx_data - 1'b1;
                        end
                    end else begin
                        cobs_code_remaining <= 0;
                    end
                end
            end
        end
    end

endmodule

`default_nettype wire
