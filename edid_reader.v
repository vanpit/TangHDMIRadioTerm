`default_nettype none

module edid_reader(
    input wire clk,
    input wire reset,
    inout wire ddc_scl,
    inout wire ddc_sda,
    output reg mode_valid = 0,
    output reg [11:0] h_active = 640,
    output reg [11:0] h_total = 800,
    output reg [11:0] h_sync_start = 656,
    output reg [11:0] h_sync_end = 752,
    output reg h_sync_positive = 0,
    output reg [11:0] v_active = 480,
    output reg [11:0] v_total = 525,
    output reg [11:0] v_sync_start = 490,
    output reg [11:0] v_sync_end = 492,
    output reg v_sync_positive = 0,
    output reg [5:0] pll_idsel = 61,
    output reg [5:0] pll_fbsel = 50
);
    localparam [3:0] ST_IDLE = 0;
    localparam [3:0] ST_START = 1;
    localparam [3:0] ST_TX = 2;
    localparam [3:0] ST_ACK = 3;
    localparam [3:0] ST_RESTART = 4;
    localparam [3:0] ST_RX = 5;
    localparam [3:0] ST_RX_ACK = 6;
    localparam [3:0] ST_STOP = 7;
    localparam [3:0] ST_PARSE = 8;
    localparam [3:0] ST_DONE = 9;
    localparam [3:0] ST_ERROR = 10;
    localparam [3:0] ST_DTD_READ = 11;
    localparam [3:0] ST_DTD_VALIDATE = 12;
    localparam [3:0] ST_DTD_EVALUATE = 13;
    localparam [3:0] ST_FALLBACK = 14;
    localparam [3:0] ST_PUBLISH = 15;

    reg [3:0] state = ST_IDLE;
    reg [1:0] phase = 0;
    reg [6:0] divider = 0;
    reg [2:0] bit_index = 7;
    reg [1:0] ack_next = 0;
    reg [7:0] tx_byte = 8'ha0;
    reg [7:0] rx_shift = 0;
    reg [6:0] byte_index = 0;
    reg [7:0] checksum = 0;
    reg scl_low = 0;
    reg sda_low = 0;
    reg [7:0] edid [0:127];
    reg [1:0] descriptor = 0;
    integer timing;
    wire [6:0] descriptor_offset = 7'd54 + descriptor * 7'd18;
    reg [15:0] pixel_clock = 0;
    reg [11:0] candidate_h = 0;
    reg [11:0] candidate_h_blank = 0;
    reg [11:0] candidate_v = 0;
    reg [11:0] candidate_v_blank = 0;
    reg [11:0] candidate_h_start = 0;
    reg [11:0] candidate_h_width = 0;
    reg [11:0] candidate_v_start = 0;
    reg [11:0] candidate_v_width = 0;
    reg [23:0] candidate_area = 0;
    reg candidate_valid = 0;
    reg [23:0] best_area = 0;
    reg [11:0] best_h = 640;
    reg [11:0] best_h_blank = 160;
    reg [11:0] best_v = 480;
    reg [11:0] best_v_blank = 45;
    reg [11:0] best_h_start = 16;
    reg [11:0] best_h_width = 96;
    reg [11:0] best_v_start = 10;
    reg [11:0] best_v_width = 2;
    reg [5:0] candidate_idsel;
    reg [5:0] candidate_fbsel;
    reg [5:0] best_idsel;
    reg [5:0] best_fbsel;
    reg [7:0] dtd_flags;
    reg [7:0] candidate_flags = 0;
    reg has_standard_800;
    reg best_h_positive;
    reg best_v_positive;

    assign ddc_scl = scl_low ? 1'b0 : 1'bz;
    assign ddc_sda = sda_low ? 1'b0 : 1'bz;

    always @(posedge clk) begin
        if (reset) begin
            state <= ST_IDLE;
            phase <= 0;
            divider <= 0;
            bit_index <= 7;
            byte_index <= 0;
            checksum <= 0;
            scl_low <= 0;
            sda_low <= 0;
            mode_valid <= 0;
        end else if (state == ST_IDLE || state == ST_DONE || state == ST_ERROR) begin
            if (state == ST_IDLE) begin
                if (divider == 67) begin
                    divider <= 0;
                    state <= ST_START;
                    phase <= 0;
                end else begin
                    divider <= divider + 1'b1;
                end
            end
        end else if (divider == 67) begin
            divider <= 0;
            case (state)
                ST_START: begin
                    case (phase)
                        0: begin scl_low <= 0; sda_low <= 0; phase <= 1; end
                        1: begin sda_low <= 1; phase <= 2; end
                        2: begin
                            scl_low <= 1;
                            tx_byte <= 8'ha0;
                            bit_index <= 7;
                            ack_next <= 0;
                            phase <= 0;
                            state <= ST_TX;
                        end
                    endcase
                end
                ST_TX: begin
                    case (phase)
                        0: begin scl_low <= 1; sda_low <= ~tx_byte[bit_index]; phase <= 1; end
                        1: begin scl_low <= 0; phase <= 2; end
                        2: phase <= 3;
                        3: begin
                            scl_low <= 1;
                            phase <= 0;
                            if (bit_index == 0) state <= ST_ACK;
                            else bit_index <= bit_index - 1'b1;
                        end
                    endcase
                end
                ST_ACK: begin
                    case (phase)
                        0: begin scl_low <= 1; sda_low <= 0; phase <= 1; end
                        1: begin scl_low <= 0; phase <= 2; end
                        2: begin
                            if (ddc_sda !== 1'b0) begin
                                state <= ST_ERROR;
                                scl_low <= 0;
                                sda_low <= 0;
                            end
                            phase <= 3;
                        end
                        3: begin
                            scl_low <= 1;
                            phase <= 0;
                            case (ack_next)
                                0: begin tx_byte <= 0; bit_index <= 7; ack_next <= 1; state <= ST_TX; end
                                1: state <= ST_RESTART;
                                2: begin tx_byte <= 8'ha1; bit_index <= 7; ack_next <= 3; state <= ST_TX; end
                                3: begin bit_index <= 7; rx_shift <= 0; state <= ST_RX; end
                            endcase
                        end
                    endcase
                end
                ST_RESTART: begin
                    case (phase)
                        0: begin scl_low <= 1; sda_low <= 0; phase <= 1; end
                        1: begin scl_low <= 0; phase <= 2; end
                        2: begin sda_low <= 1; phase <= 3; end
                        3: begin
                            scl_low <= 1;
                            tx_byte <= 8'ha1;
                            bit_index <= 7;
                            ack_next <= 3;
                            phase <= 0;
                            state <= ST_TX;
                        end
                    endcase
                end
                ST_RX: begin
                    case (phase)
                        0: begin scl_low <= 1; sda_low <= 0; phase <= 1; end
                        1: begin scl_low <= 0; phase <= 2; end
                        2: begin rx_shift[bit_index] <= ddc_sda; phase <= 3; end
                        3: begin
                            scl_low <= 1;
                            phase <= 0;
                            if (bit_index == 0) begin
                                edid[byte_index] <= rx_shift;
                                checksum <= checksum + rx_shift;
                                state <= ST_RX_ACK;
                            end else begin
                                bit_index <= bit_index - 1'b1;
                            end
                        end
                    endcase
                end
                ST_RX_ACK: begin
                    case (phase)
                        0: begin scl_low <= 1; sda_low <= byte_index != 127; phase <= 1; end
                        1: begin scl_low <= 0; phase <= 2; end
                        2: phase <= 3;
                        3: begin
                            scl_low <= 1;
                            sda_low <= 0;
                            phase <= 0;
                            if (byte_index == 127) state <= ST_STOP;
                            else begin
                                byte_index <= byte_index + 1'b1;
                                bit_index <= 7;
                                rx_shift <= 0;
                                state <= ST_RX;
                            end
                        end
                    endcase
                end
                ST_STOP: begin
                    case (phase)
                        0: begin scl_low <= 1; sda_low <= 1; phase <= 1; end
                        1: begin scl_low <= 0; phase <= 2; end
                        2: begin sda_low <= 0; phase <= 3; end
                        3: begin
                            phase <= 0;
                            state <= ST_PARSE;
                        end
                    endcase
                end
                ST_PARSE: begin
                    descriptor <= 0;
                    best_area <= 0;
                    best_h <= 640;
                    best_h_blank <= 160;
                    best_v <= 480;
                    best_v_blank <= 45;
                    best_h_start <= 16;
                    best_h_width <= 96;
                    best_v_start <= 10;
                    best_v_width <= 2;
                    best_idsel <= 61;
                    best_fbsel <= 50;
                    best_h_positive <= 0;
                    best_v_positive <= 0;
                    state <= ST_DTD_READ;
                end
                ST_DTD_READ: begin
                    pixel_clock <= {edid[descriptor_offset + 1],
                                    edid[descriptor_offset]};
                    candidate_h <= {edid[descriptor_offset + 4][7:4],
                                    edid[descriptor_offset + 2]};
                    candidate_h_blank <= {edid[descriptor_offset + 4][3:0],
                                          edid[descriptor_offset + 3]};
                    candidate_v <= {edid[descriptor_offset + 7][7:4],
                                    edid[descriptor_offset + 5]};
                    candidate_v_blank <= {edid[descriptor_offset + 7][3:0],
                                          edid[descriptor_offset + 6]};
                    candidate_h_start <= {2'b0, edid[descriptor_offset + 11][7:6],
                                          edid[descriptor_offset + 8]};
                    candidate_h_width <= {2'b0, edid[descriptor_offset + 11][5:4],
                                          edid[descriptor_offset + 9]};
                    candidate_v_start <= {6'b0, edid[descriptor_offset + 11][3:2],
                                          edid[descriptor_offset + 10][7:4]};
                    candidate_v_width <= {6'b0, edid[descriptor_offset + 11][1:0],
                                          edid[descriptor_offset + 10][3:0]};
                    candidate_flags <= edid[descriptor_offset + 17];
                    state <= ST_DTD_VALIDATE;
                end
                ST_DTD_VALIDATE: begin
                    candidate_area <= candidate_h * candidate_v;
                    candidate_valid <= pixel_clock != 0 &&
                        candidate_h != 0 && candidate_v != 0 &&
                        ({1'b0, candidate_h} + {1'b0, candidate_h_blank}) <= 13'd2047 &&
                        ({1'b0, candidate_v} + {1'b0, candidate_v_blank}) <= 13'd2047 &&
                        candidate_h_start != 0 && candidate_h_width != 0 &&
                        candidate_v_start != 0 && candidate_v_width != 0 &&
                        ({1'b0, candidate_h_start} + {1'b0, candidate_h_width}) <
                            {1'b0, candidate_h_blank} &&
                        ({1'b0, candidate_v_start} + {1'b0, candidate_v_width}) <
                            {1'b0, candidate_v_blank};
                    if (pixel_clock >= 2510 && pixel_clock <= 2530) begin
                        candidate_idsel <= 61;
                        candidate_fbsel <= 50;
                    end else if (pixel_clock >= 2690 && pixel_clock <= 2710) begin
                        candidate_idsel <= 63;
                        candidate_fbsel <= 59;
                    end else if (pixel_clock >= 3140 && pixel_clock <= 3160) begin
                        candidate_idsel <= 58;
                        candidate_fbsel <= 29;
                    end else if (pixel_clock >= 3590 && pixel_clock <= 3610) begin
                        candidate_idsel <= 61;
                        candidate_fbsel <= 44;
                    end else if (pixel_clock >= 3990 && pixel_clock <= 4010) begin
                        candidate_idsel <= 59;
                        candidate_fbsel <= 27;
                    end else begin
                        candidate_valid <= 1'b0;
                    end
                    state <= ST_DTD_EVALUATE;
                end
                ST_DTD_EVALUATE: begin
                    if (candidate_valid && candidate_area > best_area) begin
                        best_area <= candidate_area;
                        best_h <= candidate_h;
                        best_h_blank <= candidate_h_blank;
                        best_v <= candidate_v;
                        best_v_blank <= candidate_v_blank;
                        best_h_start <= candidate_h_start;
                        best_h_width <= candidate_h_width;
                        best_v_start <= candidate_v_start;
                        best_v_width <= candidate_v_width;
                        best_idsel <= candidate_idsel;
                        best_fbsel <= candidate_fbsel;
                        best_h_positive <= candidate_flags[1];
                        best_v_positive <= candidate_flags[2];
                    end
                    if (descriptor == 3)
                        state <= ST_FALLBACK;
                    else begin
                        descriptor <= descriptor + 1'b1;
                        state <= ST_DTD_READ;
                    end
                end
                ST_FALLBACK: begin
                    if ((has_standard_800 || edid[35][0]) && best_area < 480000) begin
                        best_area <= 480000;
                        best_h <= 800;
                        best_h_blank <= 256;
                        best_v <= 600;
                        best_v_blank <= 28;
                        best_h_start <= 40;
                        best_h_width <= 128;
                        best_v_start <= 1;
                        best_v_width <= 4;
                        best_idsel <= 59;
                        best_fbsel <= 27;
                        best_h_positive <= 1;
                        best_v_positive <= 1;
                    end else if (edid[35][1] && best_area < 480000) begin
                        best_area <= 480000;
                        best_h <= 800;
                        best_h_blank <= 224;
                        best_v <= 600;
                        best_v_blank <= 25;
                        best_h_start <= 24;
                        best_h_width <= 72;
                        best_v_start <= 1;
                        best_v_width <= 2;
                        best_idsel <= 61;
                        best_fbsel <= 44;
                        best_h_positive <= 1;
                        best_v_positive <= 1;
                    end
                    state <= ST_PUBLISH;
                end
                ST_PUBLISH: begin
                    if (checksum == 0 &&
                        edid[0] == 8'h00 && edid[1] == 8'hff &&
                        edid[2] == 8'hff && edid[3] == 8'hff &&
                        edid[4] == 8'hff && edid[5] == 8'hff &&
                        edid[6] == 8'hff && edid[7] == 8'h00 &&
                        best_area != 0) begin
                        mode_valid <= 1;
                        h_active <= best_h;
                        h_total <= best_h + best_h_blank;
                        h_sync_start <= best_h + best_h_start;
                        h_sync_end <= best_h + best_h_start + best_h_width;
                        h_sync_positive <= best_h_positive;
                        v_active <= best_v;
                        v_total <= best_v + best_v_blank;
                        v_sync_start <= best_v + best_v_start;
                        v_sync_end <= best_v + best_v_start + best_v_width;
                        v_sync_positive <= best_v_positive;
                        pll_idsel <= best_idsel;
                        pll_fbsel <= best_fbsel;
                    end
                    state <= ST_DONE;
                end
                default: state <= ST_ERROR;
            endcase
        end else begin
            divider <= divider + 1'b1;
        end
    end

    always @* begin
        has_standard_800 = 0;
        for (timing = 0; timing < 8; timing = timing + 1)
            if (edid[38 + timing * 2] == 8'h45 &&
                edid[39 + timing * 2] == 8'h40)
                has_standard_800 = 1;
    end
endmodule

`default_nettype wire
