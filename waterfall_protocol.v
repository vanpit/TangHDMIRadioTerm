`default_nettype none

// Receives waterfall line packets alongside the existing UART parsers.
// The staging buffer must not be read until line_pending is asserted.
module waterfall_protocol #(
    parameter integer CLK_HZ = 27000000,
    parameter integer LINE_SAMPLES = 1152
) (
    input wire clk,
    input wire reset,
    input wire [7:0] rx_data,
    input wire rx_valid,
    input wire line_release,
    output reg line_pending = 0,
    output reg [15:0] line_sequence = 0,
    output reg [31:0] line_range_id = 0,
    output reg sample_write = 0,
    output reg [10:0] sample_address = 0,
    output reg [7:0] sample_data = 0
);
    localparam integer PAYLOAD_BYTES = LINE_SAMPLES + 6;
    localparam integer RAW_BYTES = PAYLOAD_BYTES + 8;
    localparam integer MAX_ENCODED = RAW_BYTES + RAW_BYTES / 254 + 1;
    localparam integer TIMEOUT = CLK_HZ / 10;
    localparam integer TIMEOUT_BITS = TIMEOUT > 1 ? $clog2(TIMEOUT + 1) : 1;

    reg binary_mode = 0, cobs_in_frame = 0, cobs_need_zero = 0;
    reg [7:0] cobs_remaining = 0;
    reg discard = 0, capture = 0;
    reg [10:0] encoded_count = 0, decoded_count = 0;
    reg [15:0] crc = 16'hffff, received_crc = 0;
    reg [15:0] payload_length = 0, sequence_work = 0, sample_count = 0;
    reg [31:0] range_work = 0;
    reg header_valid = 0;
    reg [10:0] samples_written = 0;
    reg [2:0] ascii_state = 0;
    reg [7:0] ascii_left = 0;
    reg [TIMEOUT_BITS-1:0] timeout_count = 0;

    function [15:0] crc16_byte;
        input [15:0] current;
        input [7:0] value;
        reg [15:0] work;
        integer bit_number;
        begin
            work = current ^ {value, 8'h00};
            for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1)
                work = work[15] ? (work << 1) ^ 16'h1021 : work << 1;
            crc16_byte = work;
        end
    endfunction

    task reset_packet;
        begin
            decoded_count <= 0;
            encoded_count <= 0;
            crc <= 16'hffff;
            received_crc <= 0;
            payload_length <= 0;
            sequence_work <= 0;
            sample_count <= 0;
            range_work <= 0;
            header_valid <= 0;
            samples_written <= 0;
        end
    endtask

    task process_decoded;
        input [7:0] value;
        begin
            if (decoded_count >= RAW_BYTES) begin
                discard <= 1;
            end else begin
                decoded_count <= decoded_count + 1'b1;
                if (decoded_count < RAW_BYTES - 2)
                    crc <= crc16_byte(crc, value);
                else if (decoded_count == RAW_BYTES - 2)
                    received_crc[7:0] <= value;
                else
                    received_crc[15:8] <= value;
                case (decoded_count)
                    0: header_valid <= value == 8'h01;
                    1: header_valid <= header_valid && value == 8'h11;
                    2: payload_length[7:0] <= value;
                    3: begin
                        payload_length[15:8] <= value;
                        header_valid <= header_valid &&
                            {value, payload_length[7:0]} == PAYLOAD_BYTES;
                    end
                    4: sequence_work[7:0] <= value;
                    5: sequence_work[15:8] <= value;
                    6: range_work[7:0] <= value;
                    7: range_work[15:8] <= value;
                    8: range_work[23:16] <= value;
                    9: range_work[31:24] <= value;
                    10: sample_count[7:0] <= value;
                    11: sample_count[15:8] <= value;
                    default: if (decoded_count >= 12 &&
                                 decoded_count < RAW_BYTES - 2 && capture) begin
                        sample_write <= 1;
                        sample_address <= decoded_count - 12;
                        sample_data <= value;
                        samples_written <= samples_written + 1'b1;
                    end
                endcase
            end
        end
    endtask

    always @(posedge clk) begin
        sample_write <= 0;
        if (reset) begin
            binary_mode <= 0;
            cobs_in_frame <= 0;
            cobs_need_zero <= 0;
            cobs_remaining <= 0;
            discard <= 0;
            capture <= 0;
            ascii_state <= 0;
            ascii_left <= 0;
            timeout_count <= 0;
            line_pending <= 0;
            line_sequence <= 0;
            line_range_id <= 0;
            reset_packet();
        end else begin
            if (line_release)
                line_pending <= 0;
            if (rx_valid)
                timeout_count <= 0;
            else if (binary_mode || ascii_state != 0) begin
                if (timeout_count == TIMEOUT - 1) begin
                    timeout_count <= 0;
                    binary_mode <= 0;
                    ascii_state <= 0;
                    cobs_in_frame <= 0;
                    cobs_need_zero <= 0;
                    cobs_remaining <= 0;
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
                            cobs_need_zero <= 0;
                            cobs_remaining <= 0;
                            discard <= 0;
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
                            decoded_count == RAW_BYTES && header_valid &&
                            payload_length == PAYLOAD_BYTES &&
                            sample_count == LINE_SAMPLES &&
                            samples_written == LINE_SAMPLES &&
                            received_crc == crc) begin
                            line_pending <= 1;
                            line_sequence <= sequence_work;
                            line_range_id <= range_work;
                        end
                        binary_mode <= 0;
                    end
                    cobs_in_frame <= 0;
                    cobs_need_zero <= 0;
                    cobs_remaining <= 0;
                    discard <= 0;
                    capture <= 0;
                    reset_packet();
                end else begin
                    if (!cobs_in_frame)
                        capture <= !line_pending;
                    cobs_in_frame <= 1;
                    if (encoded_count >= MAX_ENCODED)
                        discard <= 1;
                    else
                        encoded_count <= encoded_count + 1'b1;
                    if (!discard && encoded_count < MAX_ENCODED) begin
                        if (cobs_remaining != 0) begin
                            process_decoded(rx_data);
                            cobs_remaining <= cobs_remaining - 1'b1;
                        end else begin
                            if (cobs_need_zero)
                                process_decoded(0);
                            cobs_need_zero <= rx_data != 255;
                            cobs_remaining <= rx_data - 1'b1;
                        end
                    end
                end
            end
        end
    end
endmodule

`default_nettype wire
