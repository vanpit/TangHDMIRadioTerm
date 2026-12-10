`default_nettype none

// ASCII A5/CRC-8 extension. Published snapshots remain stable until both
// destination domains acknowledge the toggle.
module waterfall_config_protocol #(
    parameter integer CLK_HZ = 27000000
) (
    input wire clk, input wire reset,
    input wire [7:0] rx_data, input wire rx_valid,
    input wire clear_request,
    input wire pixel_ack, input wire memory_ack,
    output reg clear_busy = 0,
    output reg config_toggle = 0,
    output reg display_mode = 0,
    output reg [3:0] overlay_flags = 0,
    output reg [7:0] overlay_intensity = 0,
    output reg [31:0] center = 0,
    output reg [31:0] left = 0,
    output reg [31:0] right = 0,
    output reg [31:0] range_id = 0,
    output reg range_valid = 0,
    output reg [15:0] clear_revision = 0,
    output reg [127:0] label0 = {16{8'h20}},
    output reg [127:0] label1 = {16{8'h20}},
    output reg [127:0] label2 = {16{8'h20}},
    output reg [4:0] length0 = 0,
    output reg [4:0] length1 = 0,
    output reg [4:0] length2 = 0
);
    localparam integer TIMEOUT = CLK_HZ / 10;
    localparam integer TIMEOUT_BITS = TIMEOUT > 1 ? $clog2(TIMEOUT + 1) : 1;
    reg binary_mode = 0, binary_has_data = 0;
    reg [2:0] ascii_state = 0;
    reg [7:0] command = 0;
    reg [6:0] length = 0, index = 0;
    reg [7:0] crc = 0;
    reg payload_valid = 1;
    reg [TIMEOUT_BITS-1:0] timeout_count = 0;
    reg apply_active = 0;
    reg [7:0] apply_command = 0;
    reg [6:0] apply_index = 0, apply_length = 0, payload_read_address = 0;
    wire [7:0] payload_read_data;
    reg pixel_ack_meta = 0, pixel_ack_sync = 0;
    reg memory_ack_meta = 0, memory_ack_sync = 0;
    reg pending = 0, inflight = 0;
    reg clear_published = 0;

    reg mode_work = 0;
    reg [3:0] flags_work = 0;
    reg [7:0] intensity_work = 0;
    reg [31:0] center_work = 0, left_work = 0, right_work = 0;
    reg [31:0] range_work = 0;
    reg range_valid_work = 0;
    reg [15:0] clear_work = 0;
    reg [127:0] label0_work = {16{8'h20}};
    reg [127:0] label1_work = {16{8'h20}};
    reg [127:0] label2_work = {16{8'h20}};
    reg [4:0] length0_work = 0, length1_work = 0, length2_work = 0;

    spectrum_payload_memory payload (
        .clk(clk),
        .write_enable(rx_valid && !binary_mode && ascii_state == 4),
        .write_address(index), .write_data(rx_data),
        .read_address(payload_read_address), .read_data(payload_read_data)
    );

    function [7:0] crc8_byte;
        input [7:0] current;
        input [7:0] value;
        reg [7:0] work;
        integer bit_number;
        begin
            work = current ^ value;
            for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1)
                work = work[7] ? (work << 1) ^ 8'h07 : work << 1;
            crc8_byte = work;
        end
    endfunction

    always @(posedge clk) begin
        if (reset) begin
            binary_mode <= 0;
            binary_has_data <= 0;
            ascii_state <= 0;
            command <= 0;
            length <= 0;
            index <= 0;
            crc <= 0;
            payload_valid <= 1;
            timeout_count <= 0;
            apply_active <= 0;
            apply_index <= 0;
            payload_read_address <= 0;
            pixel_ack_meta <= 0;
            pixel_ack_sync <= 0;
            memory_ack_meta <= 0;
            memory_ack_sync <= 0;
            pending <= 0;
            inflight <= 0;
            clear_busy <= 0;
            clear_published <= 0;
            config_toggle <= 0;
            display_mode <= 0;
            overlay_flags <= 0;
            overlay_intensity <= 0;
            center <= 0; left <= 0; right <= 0;
            range_id <= 0; range_valid <= 0; clear_revision <= 0;
            label0 <= {16{8'h20}}; label1 <= {16{8'h20}}; label2 <= {16{8'h20}};
            length0 <= 0; length1 <= 0; length2 <= 0;
            mode_work <= 0;
            flags_work <= 0;
            intensity_work <= 0;
            center_work <= 0; left_work <= 0; right_work <= 0;
            range_work <= 0; range_valid_work <= 0; clear_work <= 0;
            label0_work <= {16{8'h20}}; label1_work <= {16{8'h20}};
            label2_work <= {16{8'h20}};
            length0_work <= 0; length1_work <= 0; length2_work <= 0;
        end else begin
            pixel_ack_meta <= pixel_ack;
            pixel_ack_sync <= pixel_ack_meta;
            memory_ack_meta <= memory_ack;
            memory_ack_sync <= memory_ack_meta;
            if (inflight && pixel_ack_sync == config_toggle &&
                memory_ack_sync == config_toggle) begin
                inflight <= 0;
            end else if (!inflight && pending && !apply_active &&
                         !(rx_valid && !binary_mode && ascii_state == 5) &&
                         !clear_request) begin
                display_mode <= mode_work;
                overlay_flags <= flags_work;
                overlay_intensity <= intensity_work;
                center <= center_work; left <= left_work; right <= right_work;
                range_id <= range_work; range_valid <= range_valid_work;
                clear_revision <= clear_work;
                label0 <= label0_work; label1 <= label1_work; label2 <= label2_work;
                length0 <= length0_work; length1 <= length1_work; length2 <= length2_work;
                config_toggle <= !config_toggle;
                pending <= 0;
                inflight <= 1;
                if (clear_busy)
                    clear_published <= 1;
            end

            if (apply_active) begin
                case (apply_command)
                    8'h10: mode_work <= payload_read_data[0];
                    8'h11: case (apply_index)
                        0: flags_work <= payload_read_data[3:0];
                        1: intensity_work <= payload_read_data;
                        2,3,4,5: center_work[(apply_index - 2) * 8 +: 8] <= payload_read_data;
                        6,7,8,9: left_work[(apply_index - 6) * 8 +: 8] <= payload_read_data;
                        10,11,12,13: right_work[(apply_index - 10) * 8 +: 8] <= payload_read_data;
                        default: ;
                    endcase
                    8'h12: begin
                        if (apply_index < 4)
                            range_work[apply_index * 8 +: 8] <= payload_read_data;
                        else if (apply_index == 4) length0_work <= payload_read_data[4:0];
                        else if (apply_index < 21)
                            label0_work[127 - (apply_index - 5) * 8 -: 8] <= payload_read_data;
                        else if (apply_index == 21) length1_work <= payload_read_data[4:0];
                        else if (apply_index < 38)
                            label1_work[127 - (apply_index - 22) * 8 -: 8] <= payload_read_data;
                        else if (apply_index == 38) length2_work <= payload_read_data[4:0];
                        else
                            label2_work[127 - (apply_index - 39) * 8 -: 8] <= payload_read_data;
                    end
                    default: ;
                endcase
                if (apply_index == apply_length - 1'b1) begin
                    if (apply_command == 8'h12) range_valid_work <= 1;
                    apply_active <= 0;
                    pending <= 1;
                end else begin
                    apply_index <= apply_index + 1'b1;
                    payload_read_address <= apply_index + 1'b1;
                end
            end

            if (rx_valid)
                timeout_count <= 0;
            else if (binary_mode || ascii_state != 0) begin
                if (timeout_count == TIMEOUT - 1) begin
                    timeout_count <= 0;
                    binary_mode <= 0;
                    binary_has_data <= 0;
                    ascii_state <= 0;
                end else timeout_count <= timeout_count + 1'b1;
            end else timeout_count <= 0;

            if (rx_valid) begin
                if (binary_mode) begin
                    if (rx_data == 0) begin
                        if (binary_has_data) binary_mode <= 0;
                        binary_has_data <= 0;
                    end else binary_has_data <= 1;
                end else case (ascii_state)
                    0: if (rx_data == 0) begin
                        binary_mode <= 1;
                        binary_has_data <= 0;
                    end else if (rx_data == 8'ha5) begin
                        ascii_state <= 1;
                        crc <= 0;
                        payload_valid <= 1;
                    end
                    1: if (rx_data == 1) begin
                        crc <= crc8_byte(crc, rx_data);
                        ascii_state <= 2;
                    end else ascii_state <= 0;
                    2: begin
                        command <= rx_data;
                        crc <= crc8_byte(crc, rx_data);
                        ascii_state <= 3;
                    end
                    3: begin
                        crc <= crc8_byte(crc, rx_data);
                        length <= rx_data[6:0];
                        index <= 0;
                        if (rx_data > 68) ascii_state <= 0;
                        else ascii_state <= rx_data == 0 ? 5 : 4;
                    end
                    4: begin
                        crc <= crc8_byte(crc, rx_data);
                        if ((command == 8'h10 && index == 0 && rx_data > 1) ||
                            (command == 8'h11 && index == 0 && rx_data[7:4] != 0) ||
                            (command == 8'h12 &&
                             (index == 4 || index == 21 || index == 38) && rx_data > 16))
                            payload_valid <= 0;
                        if (index + 1'b1 == length) ascii_state <= 5;
                        else index <= index + 1'b1;
                    end
                    5: begin
                        if (crc == rx_data && payload_valid && !apply_active) begin
                            if (command == 8'h13 && length == 0) begin
                                clear_work <= clear_work + 1'b1;
                                pending <= 1;
                            end else if ((command == 8'h10 && length == 1) ||
                                         (command == 8'h11 && length == 14) ||
                                         (command == 8'h12 && length == 55)) begin
                                apply_active <= 1;
                                apply_command <= command;
                                apply_index <= 0;
                                apply_length <= length;
                                payload_read_address <= 0;
                            end
                        end
                        ascii_state <= 0;
                    end
                    default: ascii_state <= 0;
                endcase
            end
            if (clear_request) begin
                mode_work <= 0;
                flags_work <= 0;
                intensity_work <= 0;
                center_work <= 0;
                left_work <= 0;
                right_work <= 0;
                range_work <= 0;
                range_valid_work <= 0;
                clear_work <= clear_work + 1'b1;
                length0_work <= 0;
                length1_work <= 0;
                length2_work <= 0;
                apply_active <= 0;
                pending <= 1;
                clear_busy <= 1;
                clear_published <= 0;
            end else if (clear_busy && clear_published && !inflight) begin
                clear_busy <= 0;
                clear_published <= 0;
            end
        end
    end
endmodule

`default_nettype wire
