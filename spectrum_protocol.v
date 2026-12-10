`default_nettype none

module spectrum_protocol #(
    parameter CLK_HZ = 27000000
) (
    input wire clk,
    input wire [7:0] rx_data,
    input wire rx_valid,
    input wire clear_request,
    output reg clear_busy = 0,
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
    localparam integer TIMEOUT_WIDTH = (CLK_HZ < 1) ? 1 : $clog2(CLK_HZ + 1);
    localparam integer RX_TIMEOUT_WIDTH =
        (RX_TIMEOUT_COUNT < 1) ? 1 : $clog2(RX_TIMEOUT_COUNT + 1);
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
    reg [6:0] ascii_length = 0;
    reg [6:0] ascii_index = 0;
    reg [6:0] ascii_payload_read_address = 0;
    wire [7:0] ascii_payload_read_data;
    wire ascii_payload_write_enable =
        rx_valid && !binary_mode && ascii_mode && ascii_state == 5;
    reg [3:0] ascii_text_lengths_valid = 4'hf;
    reg ascii_apply_active = 0;
    reg [7:0] ascii_apply_command = 0;
    reg [6:0] ascii_apply_length = 0;
    reg [6:0] ascii_apply_index = 0;
    reg [7:0] ascii_crc = 0;
    reg [7:0] ascii_crc_calc = 0;
    reg packet_ack_sync0 = 0;
    reg packet_ack_sync1 = 0;
    reg [TIMEOUT_WIDTH-1:0] timeout_count = 0;
    reg [RX_TIMEOUT_WIDTH-1:0] rx_timeout_count = 0;
    reg read_bank_meta = 0;
    reg read_bank_sync = 0;
    reg config_ack_meta = 0;
    reg config_ack_sync = 0;
    reg config_pending = 0;
    reg config_inflight = 0;
    reg clear_published = 0;

    reg spectrum_enable_work = 0;
    reg [15:0] range_low_work = 0;
    reg [15:0] range_high_work = 4000;
    reg passband_enable_work = 0;
    reg [9:0] passband_left_work = 0;
    reg [9:0] passband_right_work = 1023;
    reg notch_enable_work = 0;
    reg [9:0] notch_position_work = 512;
    reg [9:0] notch_left_work = 508;
    reg [9:0] notch_right_work = 516;
    reg contour_enable_work = 0;
    reg [9:0] contour_position_work = 512;
    reg [9:0] contour_width_work = 64;
    reg [127:0] width_text_work = {16{8'h20}};
    reg [4:0] width_length_work = 0;
    reg [127:0] shift_text_work = {16{8'h20}};
    reg [4:0] shift_length_work = 0;
    reg [127:0] notch_text_work = {16{8'h20}};
    reg [4:0] notch_text_length_work = 0;
    reg [127:0] contour_text_work = {16{8'h20}};
    reg [4:0] contour_text_length_work = 0;

    spectrum_payload_memory payload_memory (
        .clk(clk),
        .write_enable(ascii_payload_write_enable),
        .write_address(ascii_index),
        .write_data(rx_data),
        .read_address(ascii_payload_read_address),
        .read_data(ascii_payload_read_data)
    );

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

    always @(posedge clk) begin
        write_en <= 0;
        if (ascii_apply_active) begin
            case (ascii_apply_command)
                8'h0A: spectrum_enable_work <= ascii_payload_read_data[0];
                8'h0B: begin
                    case (ascii_apply_index)
                        0: range_low_work[7:0] <= ascii_payload_read_data;
                        1: range_low_work[15:8] <= ascii_payload_read_data;
                        2: range_high_work[7:0] <= ascii_payload_read_data;
                        3: range_high_work[15:8] <= ascii_payload_read_data;
                        default: ;
                    endcase
                end
                8'h0C: begin
                    case (ascii_apply_index)
                        0: passband_enable_work <= ascii_payload_read_data[0];
                        1: passband_left_work[7:0] <= ascii_payload_read_data;
                        2: passband_left_work[9:8] <= ascii_payload_read_data[1:0];
                        3: passband_right_work[7:0] <= ascii_payload_read_data;
                        4: passband_right_work[9:8] <= ascii_payload_read_data[1:0];
                        default: ;
                    endcase
                end
                8'h0D: begin
                    case (ascii_apply_index)
                        0: notch_enable_work <= ascii_payload_read_data[0];
                        1: begin
                            notch_position_work[7:0] <= ascii_payload_read_data;
                            notch_left_work[7:0] <= ascii_payload_read_data;
                        end
                        2: begin
                            notch_position_work[9:8] <= ascii_payload_read_data[1:0];
                            notch_left_work[9:8] <= ascii_payload_read_data[1:0];
                        end
                        3: notch_right_work[7:0] <= ascii_payload_read_data;
                        4: notch_right_work[9:8] <= ascii_payload_read_data[1:0];
                        default: ;
                    endcase
                end
                8'h0E: begin
                    case (ascii_apply_index)
                        0: contour_enable_work <= ascii_payload_read_data[0];
                        1: contour_position_work[7:0] <= ascii_payload_read_data;
                        2: contour_position_work[9:8] <= ascii_payload_read_data[1:0];
                        3: contour_width_work[7:0] <= ascii_payload_read_data;
                        4: contour_width_work[9:8] <= ascii_payload_read_data[1:0];
                        default: ;
                    endcase
                end
                8'h0F: begin
                    if (ascii_apply_index == 0)
                        width_length_work <= ascii_payload_read_data[4:0];
                    else if (ascii_apply_index >= 1 && ascii_apply_index <= 16)
                        width_text_work[127 - ((ascii_apply_index - 1'b1) * 8) -: 8]
                            <= ascii_payload_read_data;
                    else if (ascii_apply_index == 17)
                        shift_length_work <= ascii_payload_read_data[4:0];
                    else if (ascii_apply_index >= 18 && ascii_apply_index <= 33)
                        shift_text_work[127 - ((ascii_apply_index - 7'd18) * 8) -: 8]
                            <= ascii_payload_read_data;
                    else if (ascii_apply_index == 34)
                        notch_text_length_work <= ascii_payload_read_data[4:0];
                    else if (ascii_apply_index >= 35 && ascii_apply_index <= 50)
                        notch_text_work[127 - ((ascii_apply_index - 7'd35) * 8) -: 8]
                            <= ascii_payload_read_data;
                    else if (ascii_apply_index == 51)
                        contour_text_length_work <= ascii_payload_read_data[4:0];
                    else if (ascii_apply_index >= 52 && ascii_apply_index <= 67)
                        contour_text_work[127 - ((ascii_apply_index - 7'd52) * 8) -: 8]
                            <= ascii_payload_read_data;
                end
                default: ;
            endcase
            if (ascii_apply_index == ascii_apply_length - 1'b1) begin
                ascii_apply_active <= 0;
                config_pending <= 1;
            end else begin
                ascii_apply_index <= ascii_apply_index + 1'b1;
                ascii_payload_read_address <= ascii_apply_index + 1'b1;
            end
        end
        packet_ack_sync0 <= packet_ack_toggle;
        packet_ack_sync1 <= packet_ack_sync0;
        read_bank_meta <= read_bank;
        read_bank_sync <= read_bank_meta;
        config_ack_meta <= config_ack_toggle;
        config_ack_sync <= config_ack_meta;
        if (config_inflight && config_ack_sync == config_toggle) begin
            config_inflight <= 0;
        end else if (!config_inflight && config_pending && !ascii_apply_active &&
                     !clear_request) begin
            spectrum_enable <= spectrum_enable_work;
            range_low <= range_low_work;
            range_high <= range_high_work;
            passband_enable <= passband_enable_work;
            passband_left <= passband_left_work;
            passband_right <= passband_right_work;
            notch_enable <= notch_enable_work;
            notch_position <= notch_position_work;
            notch_left <= notch_left_work;
            notch_right <= notch_right_work;
            contour_enable <= contour_enable_work;
            contour_position <= contour_position_work;
            contour_width <= contour_width_work;
            width_text <= width_text_work;
            width_length <= width_length_work;
            shift_text <= shift_text_work;
            shift_length <= shift_length_work;
            notch_text <= notch_text_work;
            notch_text_length <= notch_text_length_work;
            contour_text <= contour_text_work;
            contour_text_length <= contour_text_length_work;
            config_toggle <= ~config_toggle;
            config_pending <= 0;
            config_inflight <= 1;
            if (clear_busy)
                clear_published <= 1;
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
                            ascii_text_lengths_valid <= 4'hf;
                        end
                    end else begin
                        case (ascii_state)
                            0: begin
                                if (rx_data == 8'hA5) begin
                                    ascii_mode <= 1;
                                    ascii_state <= 1;
                                    ascii_crc_calc <= 0;
                                    ascii_text_lengths_valid <= 4'hf;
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
                                ascii_length <= rx_data[6:0];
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
                                                   ascii_apply_active <= 1;
                                                   ascii_apply_command <= ascii_command;
                                                   ascii_apply_length <= ascii_length;
                                                   ascii_apply_index <= 0;
                                                   ascii_payload_read_address <= 0;
                                        end
                                        8'h0B: if (ascii_length == 4) begin
                                                   ascii_apply_active <= 1;
                                                   ascii_apply_command <= ascii_command;
                                                   ascii_apply_length <= ascii_length;
                                                   ascii_apply_index <= 0;
                                                   ascii_payload_read_address <= 0;
                                        end
                                        8'h0C: if (ascii_length == 5) begin
                                                   ascii_apply_active <= 1;
                                                   ascii_apply_command <= ascii_command;
                                                   ascii_apply_length <= ascii_length;
                                                   ascii_apply_index <= 0;
                                                   ascii_payload_read_address <= 0;
                                        end
                                        8'h0D: if (ascii_length == 5) begin
                                                   ascii_apply_active <= 1;
                                                   ascii_apply_command <= ascii_command;
                                                   ascii_apply_length <= ascii_length;
                                                   ascii_apply_index <= 0;
                                                   ascii_payload_read_address <= 0;
                                        end
                                        8'h0E: if (ascii_length == 5) begin
                                                   ascii_apply_active <= 1;
                                                   ascii_apply_command <= ascii_command;
                                                   ascii_apply_length <= ascii_length;
                                                   ascii_apply_index <= 0;
                                                   ascii_payload_read_address <= 0;
                                        end
                                        8'h0F: if (ascii_length == 68 &&
                                                   &ascii_text_lengths_valid) begin
                                                   ascii_apply_active <= 1;
                                                   ascii_apply_command <= ascii_command;
                                                   ascii_apply_length <= ascii_length;
                                                   ascii_apply_index <= 0;
                                                   ascii_payload_read_address <= 0;
                                        end
                                        default: ;
                                    endcase
                                end
                                reset_ascii();
                            end
                            5: begin
                                if (ascii_index == 0)
                                    ascii_text_lengths_valid[0] <= rx_data <= 16;
                                else if (ascii_index == 17)
                                    ascii_text_lengths_valid[1] <= rx_data <= 16;
                                else if (ascii_index == 34)
                                    ascii_text_lengths_valid[2] <= rx_data <= 16;
                                else if (ascii_index == 51)
                                    ascii_text_lengths_valid[3] <= rx_data <= 16;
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
        if (clear_request) begin
            spectrum_enable_work <= 0;
            range_low_work <= 0;
            range_high_work <= 4000;
            passband_enable_work <= 0;
            passband_left_work <= 0;
            passband_right_work <= 1023;
            notch_enable_work <= 0;
            notch_position_work <= 512;
            notch_left_work <= 508;
            notch_right_work <= 516;
            contour_enable_work <= 0;
            contour_position_work <= 512;
            contour_width_work <= 64;
            width_length_work <= 0;
            shift_length_work <= 0;
            notch_text_length_work <= 0;
            contour_text_length_work <= 0;
            ascii_apply_active <= 0;
            config_pending <= 1;
            fresh_frame <= 0;
            clear_busy <= 1;
            clear_published <= 0;
        end else if (clear_busy && clear_published && !config_inflight &&
                     !packet_pending) begin
            clear_busy <= 0;
            clear_published <= 0;
        end
    end

endmodule

`default_nettype wire
