`default_nettype none

module callsign_protocol #(
    parameter CLK_HZ = 27000000
) (
    input wire clk,
    input wire [7:0] rx_data,
    input wire rx_valid,
    output reg identify_request = 1'b0,
    output reg clear_all_request = 1'b0,
    output reg [127:0] callsign = {16{8'h20}},
    output reg [4:0] callsign_length = 0,
    output reg [127:0] callsign_colors = {16{8'hff}},
    output reg [127:0] frequency = {16{8'h20}},
    output reg [4:0] frequency_length = 0,
    output reg [23:0] frequency_color = 24'h4080ff,
    output reg [127:0] alert = {16{8'h20}},
    output reg [4:0] alert_length = 0,
    output reg [23:0] alert_color = 24'hff0000,
    output reg alert_blink = 1'b0,
    output reg alert_phase = 1'b1,
    output reg config_update_toggle = 1'b0
);
    localparam [2:0] WAIT_SOF = 3'd0;
    localparam [2:0] READ_VERSION = 3'd1;
    localparam [2:0] READ_COMMAND = 3'd2;
    localparam [2:0] READ_LENGTH = 3'd3;
    localparam [2:0] READ_PAYLOAD = 3'd4;
    localparam [2:0] READ_CRC = 3'd5;
    localparam [7:0] SOF = 8'hA5;
    localparam [7:0] PROTOCOL_VERSION = 8'h01;
    localparam [7:0] SET_CALLSIGN = 8'h01;
    localparam [7:0] SET_FREQUENCY = 8'h02;
    localparam [7:0] CLEAR_ENTRY = 8'h03;
    localparam [7:0] GET_DEVICE_ID = 8'h04;
    localparam [7:0] SET_CALLSIGN_COLORS = 8'h05;
    localparam [7:0] SET_FREQUENCY_COLOR = 8'h06;
    localparam [7:0] SET_ALERT = 8'h07;
    localparam [7:0] SET_ALERT_STYLE = 8'h08;
    localparam [7:0] CLEAR_ALERT = 8'h09;
    localparam [7:0] CLEAR_ALL = 8'h14;
    localparam integer BLINK_CYCLES = CLK_HZ / 2;
    localparam integer BLINK_WIDTH = (BLINK_CYCLES > 1) ? $clog2(BLINK_CYCLES) : 1;

    reg [BLINK_WIDTH-1:0] blink_count = 0;
    reg [2:0] state = WAIT_SOF;
    reg [7:0] version = 0;
    reg [7:0] command = 0;
    reg [7:0] payload_length = 0;
    reg [7:0] crc = 0;
    reg [4:0] payload_index = 0;
    reg payload_valid = 1'b0;
    reg [7:0] payload [0:15];
    integer i;

    function [7:0] crc8_next;
        input [7:0] current_crc;
        input [7:0] value;
        reg [7:0] work;
        integer bit_number;
        begin
            work = current_crc ^ value;
            for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1) begin
                if (work[7])
                    work = (work << 1) ^ 8'h07;
                else
                    work = work << 1;
            end
            crc8_next = work;
        end
    endfunction

    function is_callsign_character;
        input [7:0] value;
        begin
            is_callsign_character =
                (value >= "A" && value <= "Z") ||
                (value >= "0" && value <= "9") ||
                value == "/" || value == "-";
        end
    endfunction

    function is_frequency_character;
        input [7:0] value;
        begin
            is_frequency_character =
                (value >= "A" && value <= "Z") ||
                (value >= "a" && value <= "z") ||
                (value >= "0" && value <= "9") ||
                value == "." || value == "," || value == "+" ||
                value == "-" || value == "/" || value == " ";
        end
    endfunction

    function is_payload_character;
        input [7:0] value;
        input [7:0] command_code;
        begin
            case (command_code)
                SET_CALLSIGN: is_payload_character = is_callsign_character(value);
                SET_FREQUENCY: is_payload_character = is_frequency_character(value);
                SET_ALERT: is_payload_character = is_frequency_character(value);
                SET_CALLSIGN_COLORS: is_payload_character = 1'b1;
                SET_FREQUENCY_COLOR: is_payload_character = 1'b1;
                SET_ALERT_STYLE: is_payload_character = 1'b1;
                default: is_payload_character = 1'b0;
            endcase
        end
    endfunction

    always @(posedge clk) begin
        identify_request <= 1'b0;
        clear_all_request <= 1'b0;
        if (!alert_blink || alert_length == 0) begin
            blink_count <= 0;
            alert_phase <= 1'b1;
        end else if (blink_count == BLINK_CYCLES - 1) begin
            blink_count <= 0;
            alert_phase <= !alert_phase;
        end else begin
            blink_count <= blink_count + 1'b1;
        end
        if (rx_valid) begin
            case (state)
                WAIT_SOF: begin
                    if (rx_data == SOF) begin
                        crc <= 0;
                        state <= READ_VERSION;
                    end
                end
                READ_VERSION: begin
                    version <= rx_data;
                    crc <= crc8_next(crc, rx_data);
                    state <= READ_COMMAND;
                end
                READ_COMMAND: begin
                    command <= rx_data;
                    crc <= crc8_next(crc, rx_data);
                    state <= READ_LENGTH;
                end
                READ_LENGTH: begin
                    crc <= crc8_next(crc, rx_data);
                    payload_length <= rx_data;
                    payload_index <= 0;
                    if (rx_data == 0 &&
                        (command == CLEAR_ENTRY || command == GET_DEVICE_ID ||
                         command == CLEAR_ALERT || command == CLEAR_ALL)) begin
                        payload_valid <= 1'b1;
                        state <= READ_CRC;
                    end else if (rx_data == 0 || rx_data > 16) begin
                        payload_valid <= 1'b0;
                        state <= WAIT_SOF;
                    end else begin
                        payload_valid <= 1'b1;
                        state <= READ_PAYLOAD;
                    end
                end
                READ_PAYLOAD: begin
                    payload[payload_index] <= rx_data;
                    crc <= crc8_next(crc, rx_data);
                    if (!is_payload_character(rx_data, command))
                        payload_valid <= 1'b0;
                    if (payload_index + 1'b1 == payload_length)
                        state <= READ_CRC;
                    else
                        payload_index <= payload_index + 1'b1;
                end
                READ_CRC: begin
                    if (rx_data == crc && version == PROTOCOL_VERSION &&
                        payload_valid) begin
                        case (command)
                            SET_CALLSIGN: begin
                                callsign <= {16{8'h20}};
                                callsign_colors <= {16{8'hff}};
                                for (i = 0; i < 16; i = i + 1) begin
                                    if (i < payload_length)
                                        callsign[127 - (i * 8) -: 8] <= payload[i];
                                end
                                callsign_length <= payload_length[4:0];
                                config_update_toggle <= ~config_update_toggle;
                            end
                            SET_FREQUENCY: begin
                                frequency <= {16{8'h20}};
                                for (i = 0; i < 16; i = i + 1) begin
                                    if (i < payload_length)
                                        frequency[127 - (i * 8) -: 8] <= payload[i];
                                end
                                frequency_length <= payload_length[4:0];
                                config_update_toggle <= ~config_update_toggle;
                            end
                            SET_ALERT: begin
                                alert <= {16{8'h20}};
                                for (i = 0; i < 16; i = i + 1) begin
                                    if (i < payload_length)
                                        alert[127 - (i * 8) -: 8] <= payload[i];
                                end
                                alert_length <= payload_length[4:0];
                                blink_count <= 0;
                                alert_phase <= 1'b1;
                                config_update_toggle <= ~config_update_toggle;
                            end
                            SET_CALLSIGN_COLORS: begin
                                if (payload_length == callsign_length && callsign_length != 0) begin
                                    for (i = 0; i < 16; i = i + 1) begin
                                        if (i < payload_length)
                                            callsign_colors[127 - (i * 8) -: 8] <= payload[i];
                                    end
                                    config_update_toggle <= ~config_update_toggle;
                                end
                            end
                            SET_FREQUENCY_COLOR: begin
                                if (payload_length == 3) begin
                                    frequency_color <= {payload[0], payload[1], payload[2]};
                                    config_update_toggle <= ~config_update_toggle;
                                end
                            end
                            SET_ALERT_STYLE: begin
                                if (payload_length == 4 && (payload[3] == 0 || payload[3] == 1)) begin
                                    alert_color <= {payload[0], payload[1], payload[2]};
                                    alert_blink <= payload[3][0];
                                    blink_count <= 0;
                                    alert_phase <= 1'b1;
                                    config_update_toggle <= ~config_update_toggle;
                                end
                            end
                            CLEAR_ALERT: begin
                                alert <= {16{8'h20}};
                                alert_length <= 0;
                                blink_count <= 0;
                                alert_phase <= 1'b1;
                                config_update_toggle <= ~config_update_toggle;
                            end
                            CLEAR_ENTRY, CLEAR_ALL: begin
                                if (command == CLEAR_ALL)
                                    clear_all_request <= 1'b1;
                                callsign <= {16{8'h20}};
                                callsign_length <= 0;
                                callsign_colors <= {16{8'hff}};
                                config_update_toggle <= ~config_update_toggle;
                                frequency <= {16{8'h20}};
                                frequency_length <= 0;
                                frequency_color <= 24'h4080ff;
                                alert <= {16{8'h20}};
                                alert_length <= 0;
                                alert_color <= 24'hff0000;
                                alert_blink <= 1'b0;
                                blink_count <= 0;
                                alert_phase <= 1'b1;
                            end
                            GET_DEVICE_ID: identify_request <= 1'b1;
                        endcase
                    end
                    state <= WAIT_SOF;
                end
                default: state <= WAIT_SOF;
            endcase
        end
    end
endmodule

`default_nettype wire
