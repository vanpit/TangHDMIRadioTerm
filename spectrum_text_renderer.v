`default_nettype none

module spectrum_text_renderer #(
    parameter SDRAM_STATUS_ENABLE = 0,
    parameter RF_ENABLE = 0
) (
    input wire clk,
    input wire reset,
    input wire [11:0] x,
    input wire line_start,
    input wire [11:0] y,
    input wire [11:0] scale_top,
    input wire [11:0] filter_top,
    input wire [11:0] status_left,
    input wire [11:0] status_top,
    input wire [1:0] status,
    input wire rf_mode,
    input wire [11:0] rf_x0, rf_x1, rf_x2,
    input wire [4:0] rf_length0, rf_length1, rf_length2,
    input wire [7:0] rf_char,
    output wire [5:0] rf_address,
    input wire [11:0] scale_x0,
    input wire [11:0] scale_x1,
    input wire [11:0] scale_x2,
    input wire [11:0] scale_x3,
    input wire [11:0] scale_x4,
    input wire [11:0] width_label_x,
    input wire [11:0] width_value_x,
    input wire [11:0] shift_label_x,
    input wire [11:0] shift_value_x,
    input wire [11:0] notch_label_x,
    input wire [11:0] notch_value_x,
    input wire [11:0] contour_label_x,
    input wire [11:0] contour_value_x,
    input wire [4:0] width_length,
    input wire [4:0] shift_length,
    input wire [4:0] notch_length,
    input wire [4:0] contour_length,
    input wire [7:0] text_char,
    output wire [5:0] text_address,
    output reg pixel_on = 0,
    output reg value_pixel_on = 0,
    output reg status_pixel_on = 0
);
    wire rf_active = RF_ENABLE != 0 && rf_mode;
    localparam [3:0] AREA_NONE = 4'd0;
    localparam [3:0] AREA_WIDTH_NAME = 4'd1;
    localparam [3:0] AREA_WIDTH_VALUE = 4'd2;
    localparam [3:0] AREA_SHIFT_NAME = 4'd3;
    localparam [3:0] AREA_SHIFT_VALUE = 4'd4;
    localparam [3:0] AREA_NOTCH_NAME = 4'd5;
    localparam [3:0] AREA_NOTCH_VALUE = 4'd6;
    localparam [3:0] AREA_CONTOUR_NAME = 4'd7;
    localparam [3:0] AREA_CONTOUR_VALUE = 4'd8;
    localparam [3:0] AREA_SCALE0 = 4'd9;
    localparam [3:0] AREA_SCALE1 = 4'd10;
    localparam [3:0] AREA_SCALE2 = 4'd11;
    localparam [3:0] AREA_SCALE3 = 4'd12;
    localparam [3:0] AREA_SCALE4 = 4'd13;
    localparam [3:0] AREA_STATUS = 4'd14;

    reg scale_row_valid = 0;
    reg filter_row_valid = 0;
    reg [2:0] scale_row = 0;
    reg [2:0] filter_row = 0;
    reg status_row_valid = 0;
    reg [2:0] status_row = 0;
    wire [11:0] scale_row_diff = y - scale_top;
    wire [11:0] filter_row_diff = y - filter_top;
    wire [11:0] status_row_diff = y - status_top;

    always @(posedge clk) begin
        if (reset) begin
            scale_row_valid <= 0;
            filter_row_valid <= 0;
            scale_row <= 0;
            filter_row <= 0;
            status_row <= 0;
            status_row_valid <= 0;
        end else if (line_start) begin
            scale_row <= scale_row_diff[3:1];
            filter_row <= filter_row_diff[3:1];
            scale_row_valid <= y >= scale_top && y < scale_top + 12'd14;
            filter_row_valid <= y >= filter_top && y < filter_top + 12'd14;
            status_row <= status_row_diff[3:1];
            status_row_valid <= y >= status_top && y < status_top + 12'd14;
        end
    end

    reg [3:0] start_area;
    reg [4:0] start_length;
    always @* begin
        start_area = AREA_NONE;
        start_length = 0;
        if (SDRAM_STATUS_ENABLE && status_row_valid && x == status_left - 1'b1) begin
            start_area = AREA_STATUS;
            start_length = 5'd10;
        end
        if (start_area == AREA_NONE && filter_row_valid && !rf_active) begin
            if (x == width_label_x - 1'b1) begin
                start_area = AREA_WIDTH_NAME;
                start_length = 5'd5;
            end else if (x == width_value_x - 1'b1 && width_length != 0) begin
                start_area = AREA_WIDTH_VALUE;
                start_length = width_length;
            end else if (x == shift_label_x - 1'b1) begin
                start_area = AREA_SHIFT_NAME;
                start_length = 5'd5;
            end else if (x == shift_value_x - 1'b1 && shift_length != 0) begin
                start_area = AREA_SHIFT_VALUE;
                start_length = shift_length;
            end else if (x == notch_label_x - 1'b1) begin
                start_area = AREA_NOTCH_NAME;
                start_length = 5'd5;
            end else if (x == notch_value_x - 1'b1 && notch_length != 0) begin
                start_area = AREA_NOTCH_VALUE;
                start_length = notch_length;
            end else if (x == contour_label_x - 1'b1) begin
                start_area = AREA_CONTOUR_NAME;
                start_length = 5'd7;
            end else if (x == contour_value_x - 1'b1 && contour_length != 0) begin
                start_area = AREA_CONTOUR_VALUE;
                start_length = contour_length;
            end
        end
        if (start_area == AREA_NONE && scale_row_valid) begin
            if (rf_active && rf_length0 != 0 && x == rf_x0 - 1'b1) begin
                start_area = AREA_SCALE0;
                start_length = rf_length0;
            end else if (rf_active && rf_length1 != 0 && x == rf_x1 - 1'b1) begin
                start_area = AREA_SCALE1;
                start_length = rf_length1;
            end else if (rf_active && rf_length2 != 0 && x == rf_x2 - 1'b1) begin
                start_area = AREA_SCALE2;
                start_length = rf_length2;
            end else if (!rf_active && x == scale_x0 - 1'b1) begin
                start_area = AREA_SCALE0;
                start_length = 5'd15;
            end else if (!rf_active && x == scale_x1 - 1'b1) begin
                start_area = AREA_SCALE1;
                start_length = 5'd15;
            end else if (!rf_active && x == scale_x2 - 1'b1) begin
                start_area = AREA_SCALE2;
                start_length = 5'd15;
            end else if (!rf_active && x == scale_x3 - 1'b1) begin
                start_area = AREA_SCALE3;
                start_length = 5'd15;
            end else if (!rf_active && x == scale_x4 - 1'b1) begin
                start_area = AREA_SCALE4;
                start_length = 5'd1;
            end
        end
    end

    reg [3:0] area = AREA_NONE;
    reg [3:0] phase = 0;
    reg [2:0] col = 0;
    reg [3:0] index = 0;
    reg [4:0] area_length = 0;
    reg running = 0;
    reg [3:0] text_source_area;
    reg [3:0] text_source_index;
    reg [5:0] text_address_value;
    wire status_start = SDRAM_STATUS_ENABLE && status_row_valid &&
        x == status_left - 1'b1;
    wire rf_start0 = scale_row_valid && rf_length0 != 0 &&
        x == rf_x0 - 1'b1;
    wire rf_start1 = scale_row_valid && rf_length1 != 0 &&
        x == rf_x1 - 1'b1;
    wire rf_start2 = scale_row_valid && rf_length2 != 0 &&
        x == rf_x2 - 1'b1;
    wire rf_start = status_start || rf_start0 || rf_start1 || rf_start2;
    wire [1:0] rf_start_bank = status_start || rf_start0 ? 2'd0 :
        rf_start1 ? 2'd1 : rf_start2 ? 2'd2 : 2'd0;
    wire [1:0] rf_area_bank = area == AREA_SCALE1 ? 2'd1 :
        area == AREA_SCALE2 ? 2'd2 : 2'd0;
    wire prefetch_next_character = running && phase == 4'd1 &&
        col == 3'd5 && index < area_length - 1'b1;
    always @* begin
        text_source_area = start_area != AREA_NONE ? start_area : area;
        if (start_area != AREA_NONE)
            text_source_index = 4'd0;
        else if (prefetch_next_character)
            text_source_index = index + 1'b1;
        else
            text_source_index = index;
        case (text_source_area)
            AREA_WIDTH_VALUE: text_address_value = {2'd0, text_source_index};
            AREA_SHIFT_VALUE: text_address_value = {2'd1, text_source_index};
            AREA_NOTCH_VALUE: text_address_value = {2'd2, text_source_index};
            AREA_CONTOUR_VALUE: text_address_value = {2'd3, text_source_index};
            default: text_address_value = 0;
        endcase
    end
    assign text_address = text_address_value;
    assign rf_address = rf_start ? {rf_start_bank, 4'd0} :
        {rf_area_bank, prefetch_next_character ? index + 1'b1 : index};

    always @(posedge clk) begin
        if (reset) begin
            area <= AREA_NONE;
            phase <= 0;
            col <= 0;
            index <= 0;
            area_length <= 0;
            running <= 0;
        end else if (line_start) begin
            area <= AREA_NONE;
            phase <= 0;
            col <= 0;
            index <= 0;
            area_length <= 0;
            running <= 0;
        end else if (start_area != AREA_NONE) begin
            area <= start_area;
            phase <= 0;
            col <= 0;
            index <= 0;
            area_length <= start_length;
            running <= 1;
        end else if (running) begin
            if (phase == 4'd1) begin
                phase <= 0;
                if (col == 3'd5) begin
                    col <= 0;
                    if (index == area_length - 1'b1)
                        running <= 0;
                    else
                        index <= index + 1'b1;
                end else begin
                    col <= col + 1'b1;
                end
            end else begin
                phase <= phase + 1'b1;
            end
        end
    end

    reg [7:0] char_s1 = 0;
    reg [2:0] col_s1 = 0;
    reg [2:0] row_s1 = 0;
    reg valid_s1 = 0;
    reg value_s1 = 0;
    reg status_s1 = 0;
    reg [7:0] selected_char;
    always @* begin
        selected_char = 8'h20;
        case (area)
            AREA_WIDTH_NAME: begin
                case (index)
                    0: selected_char = "W";
                    1: selected_char = "I";
                    2: selected_char = "D";
                    3: selected_char = "T";
                    4: selected_char = "H";
                    default: selected_char = 8'h20;
                endcase
            end
            AREA_WIDTH_VALUE: selected_char = text_char;
            AREA_SHIFT_NAME: begin
                case (index)
                    0: selected_char = "S";
                    1: selected_char = "H";
                    2: selected_char = "I";
                    3: selected_char = "F";
                    4: selected_char = "T";
                    default: selected_char = 8'h20;
                endcase
            end
            AREA_SHIFT_VALUE: selected_char = text_char;
            AREA_NOTCH_NAME: begin
                case (index)
                    0: selected_char = "N";
                    1: selected_char = "O";
                    2: selected_char = "T";
                    3: selected_char = "C";
                    4: selected_char = "H";
                    default: selected_char = 8'h20;
                endcase
            end
            AREA_NOTCH_VALUE: selected_char = text_char;
            AREA_CONTOUR_NAME: begin
                case (index)
                    0: selected_char = "C";
                    1: selected_char = "O";
                    2: selected_char = "N";
                    3: selected_char = "T";
                    4: selected_char = "O";
                    5: selected_char = "U";
                    6: selected_char = "R";
                    default: selected_char = 8'h20;
                endcase
            end
            AREA_CONTOUR_VALUE: selected_char = text_char;
            AREA_SCALE0: begin
                if (rf_active) selected_char = index < rf_length0 ? rf_char : 8'h20;
                else case (index)
                    0, 12: selected_char = "0";
                    13: selected_char = ".";
                    14: selected_char = "5";
                    default: selected_char = 8'h20;
                endcase
            end
            AREA_SCALE1: begin
                if (rf_active) selected_char = index < rf_length1 ? rf_char : 8'h20;
                else case (index)
                    0, 12: selected_char = "1";
                    13: selected_char = ".";
                    14: selected_char = "5";
                    default: selected_char = 8'h20;
                endcase
            end
            AREA_SCALE2: begin
                if (rf_active) selected_char = index < rf_length2 ? rf_char : 8'h20;
                else case (index)
                    0, 12: selected_char = "2";
                    13: selected_char = ".";
                    14: selected_char = "5";
                    default: selected_char = 8'h20;
                endcase
            end
            AREA_SCALE3: begin
                case (index)
                    0, 12: selected_char = "3";
                    13: selected_char = ".";
                    14: selected_char = "5";
                    default: selected_char = 8'h20;
                endcase
            end
            AREA_SCALE4: selected_char = "4";
            AREA_STATUS: begin
                case (index)
                    0: selected_char = "S";
                    1: selected_char = "D";
                    2: selected_char = "R";
                    3: selected_char = "A";
                    4: selected_char = "M";
                    5: selected_char = " ";
                    6: case (status)
                        0: selected_char = "I";
                        1: selected_char = "T";
                        2: selected_char = "O";
                        default: selected_char = "E";
                    endcase
                    7: case (status)
                        0: selected_char = "N";
                        1: selected_char = "E";
                        2: selected_char = "K";
                        default: selected_char = "R";
                    endcase
                    8: case (status)
                        0: selected_char = "I";
                        1: selected_char = "S";
                        3: selected_char = "R";
                        default: selected_char = " ";
                    endcase
                    9: if (status == 0 || status == 1) selected_char = "T";
                    default: selected_char = " ";
                endcase
            end
            default: selected_char = 8'h20;
        endcase
    end

    always @(posedge clk) begin
        if (reset) begin
            char_s1 <= 0;
            col_s1 <= 0;
            row_s1 <= 0;
            valid_s1 <= 0;
            value_s1 <= 0;
            status_s1 <= 0;
        end else begin
            char_s1 <= selected_char;
            col_s1 <= col;
            row_s1 <= area == AREA_STATUS ? status_row :
                      (area == AREA_SCALE0 || area == AREA_SCALE1 ||
                       area == AREA_SCALE2 || area == AREA_SCALE3 ||
                       area == AREA_SCALE4) ? scale_row : filter_row;
            valid_s1 <= running && col != 3'd5 &&
                (area == AREA_STATUS ? status_row_valid :
                 (area >= AREA_SCALE0 && area <= AREA_SCALE4)
                    ? scale_row_valid : filter_row_valid);
            status_s1 <= area == AREA_STATUS;
            value_s1 <= running &&
                (area == AREA_WIDTH_VALUE || area == AREA_SHIFT_VALUE ||
                 area == AREA_NOTCH_VALUE || area == AREA_CONTOUR_VALUE);
        end
    end

    wire [34:0] bitmap = frequency_glyph(char_s1);
    reg [4:0] row_bits;
    always @* begin
        case (row_s1)
            3'd0: row_bits = bitmap[34:30];
            3'd1: row_bits = bitmap[29:25];
            3'd2: row_bits = bitmap[24:20];
            3'd3: row_bits = bitmap[19:15];
            3'd4: row_bits = bitmap[14:10];
            3'd5: row_bits = bitmap[9:5];
            3'd6: row_bits = bitmap[4:0];
            default: row_bits = 5'b0;
        endcase
    end
    reg glyph_bit;
    always @* begin
        case (col_s1)
            3'd0: glyph_bit = row_bits[4];
            3'd1: glyph_bit = row_bits[3];
            3'd2: glyph_bit = row_bits[2];
            3'd3: glyph_bit = row_bits[1];
            3'd4: glyph_bit = row_bits[0];
            default: glyph_bit = 1'b0;
        endcase
    end

    always @(posedge clk) begin
        if (reset) begin
            pixel_on <= 0;
            value_pixel_on <= 0;
            status_pixel_on <= 0;
        end else begin
            pixel_on <= valid_s1 && glyph_bit && !status_s1;
            value_pixel_on <= valid_s1 && value_s1 && glyph_bit;
            status_pixel_on <= valid_s1 && status_s1 && glyph_bit;
        end
    end

    function [34:0] glyph;
        input [7:0] character_code;
        begin
            case (character_code)
                "A": glyph = 35'b01110100011000111111100011000110001;
                "B": glyph = 35'b11110100011000111110100011000111110;
                "C": glyph = 35'b01111100001000010000100001000001111;
                "D": glyph = 35'b11110100011000110001100011000111110;
                "E": glyph = 35'b11111100001000011110100001000011111;
                "F": glyph = 35'b11111100001000011110100001000010000;
                "G": glyph = 35'b01111100001000010111100011000101111;
                "H": glyph = 35'b10001100011000111111100011000110001;
                "I": glyph = 35'b11111001000010000100001000010011111;
                "J": glyph = 35'b00111000100001000010100101001001100;
                "K": glyph = 35'b10001100101010011000101001001010001;
                "L": glyph = 35'b10000100001000010000100001000011111;
                "M": glyph = 35'b10001110111010110101100011000110001;
                "N": glyph = 35'b10001110011010110011100011000110001;
                "O": glyph = 35'b01110100011000110001100011000101110;
                "P": glyph = 35'b11110100011000111110100001000010000;
                "Q": glyph = 35'b01110100011000110001101011001001101;
                "R": glyph = 35'b11110100011000111110101001001010001;
                "S": glyph = 35'b01111100001000001110000010000111110;
                "T": glyph = 35'b11111001000010000100001000010000100;
                "U": glyph = 35'b10001100011000110001100011000101110;
                "V": glyph = 35'b10001100011000110001100010101000100;
                "W": glyph = 35'b10001100011000110101101011101110001;
                "X": glyph = 35'b10001100010101000100010101000110001;
                "Y": glyph = 35'b10001100010101000100001000010000100;
                "Z": glyph = 35'b11111000010001000100010001000011111;
                "0": glyph = 35'b01110100011001110101110011000101110;
                "1": glyph = 35'b00100011000010000100001000010001110;
                "2": glyph = 35'b01110100010000100110010001000011111;
                "3": glyph = 35'b11110000010000101110000011000101110;
                "4": glyph = 35'b00010001100101010010111110001000010;
                "5": glyph = 35'b11111100001000011110000010000111110;
                "6": glyph = 35'b01110100001000011110100011000101110;
                "7": glyph = 35'b11111000010001000100010000100001000;
                "8": glyph = 35'b01110100011000101110100011000101110;
                "9": glyph = 35'b01110100011000101111000010000101110;
                "/": glyph = 35'b00001000100001000100010001000010000;
                "-": glyph = 35'b00000000000000011111000000000000000;
                default: glyph = 35'b0;
            endcase
        end
    endfunction

    function [34:0] frequency_glyph;
        input [7:0] character_code;
        reg [7:0] uppercase;
        begin
            case (character_code)
                ".": frequency_glyph = 35'b00000_00000_00000_00000_00000_00000_00100;
                ",": frequency_glyph = 35'b00000_00000_00000_00000_00000_00100_01000;
                "+": frequency_glyph = 35'b00000_00100_00100_11111_00100_00100_00000;
                "m": frequency_glyph = 35'b00000_00000_11010_10101_10101_10101_10101;
                "h": frequency_glyph = 35'b10000_10000_10110_11001_10001_10001_10001;
                "z": frequency_glyph = 35'b00000_00000_11111_00010_00100_01000_11111;
                "k": frequency_glyph = 35'b10000_10000_10010_10100_11000_10100_10010;
                "g": frequency_glyph = 35'b00000_01111_10001_10001_01111_00001_01110;
                default: begin
                    if (character_code >= "a" && character_code <= "z")
                        uppercase = character_code - 8'd32;
                    else
                        uppercase = character_code;
                    frequency_glyph = glyph(uppercase);
                end
            endcase
        end
    endfunction
endmodule

`default_nettype wire
