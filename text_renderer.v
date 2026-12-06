`default_nettype none

// Glyph text renderer with counter-based horizontal scanning. Character
// index, glyph column and pixel phase are tracked with small counters that
// start at the registered left edge of the text area, so no per-pixel
// division or modulo is required. Only the 8-bit character and its 8-bit
// color are fetched from the wide input buses, in a single early stage;
// the 128-bit buses themselves are never carried through the pipeline.
//
// Output alignment: pixel_on/color are stage-2 signals (they describe the
// pixel whose x coordinate was current two clock cycles earlier).
module text_renderer #(
    // log2 of pixels per glyph unit at the two supported scales
    parameter UNIT_SHIFT_HI = 4,
    parameter UNIT_SHIFT_LO = 3,
    // 1 selects the extended frequency glyph set (lowercase forms)
    parameter FREQ_GLYPHS = 0,
    parameter MAIN_MEMORY = 0
)(
    input wire clk,
    input wire reset,
    input wire [11:0] x_next,
    input wire line_start,
    input wire [11:0] y,
    // Registered geometry from the layout engine
    input wire scale16,
    input wire [11:0] left,
    input wire [11:0] top,
    input wire [11:0] height,
    input wire [4:0] length,
    input wire [7:0] text_char,
    input wire [7:0] text_color,
    output wire [3:0] text_address,
    // Compatibility inputs for reference and spectrum simulations.
    input wire [127:0] text,
    input wire [127:0] colors,
    output reg pixel_on = 0,
    output reg [7:0] color = 0
);
    wire [3:0] phase_last = scale16 ? (4'd1 << UNIT_SHIFT_HI) - 4'd1
                                    : (4'd1 << UNIT_SHIFT_LO) - 4'd1;

    // Per-line row decode, registered once per scanline.
    reg [2:0] row = 0;
    reg row_valid = 0;
    wire [11:0] row_diff = y - top;
    wire [11:0] row_units = scale16 ? (row_diff >> UNIT_SHIFT_HI)
                                    : (row_diff >> UNIT_SHIFT_LO);

    // Horizontal scan counters (stage 0, aligned with the x counter).
    reg [3:0] phase = 0;
    reg [2:0] col = 0;
    reg [3:0] index = 0;
    reg running = 0;
    assign text_address = index;

    always @(posedge clk) begin
        if (reset) begin
            row <= 0;
            row_valid <= 0;
            phase <= 0;
            col <= 0;
            index <= 0;
            running <= 0;
        end else begin
            if (line_start) begin
                row <= row_units[2:0];
                row_valid <= y >= top && y < top + height;
            end
            if (x_next == left && length != 0) begin
                phase <= 0;
                col <= 0;
                index <= 0;
                running <= 1;
            end else if (running) begin
                if (phase == phase_last) begin
                    phase <= 0;
                    if (col == 3'd5) begin
                        col <= 0;
                        if (index == length - 1'b1)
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
    end

    // Stage 1: fetch the addressed character and color (narrow 8-bit values).
    reg [7:0] char_s1 = 0;
    reg [7:0] color_s1 = 0;
    reg [2:0] col_s1 = 0;
    reg [2:0] row_s1 = 0;
    reg valid_s1 = 0;

    always @(posedge clk) begin
        if (reset) begin
            char_s1 <= 0;
            color_s1 <= 0;
            col_s1 <= 0;
            row_s1 <= 0;
            valid_s1 <= 0;
        end else begin
            char_s1 <= MAIN_MEMORY ? text_char :
                       text[127 - (index * 8) -: 8];
            color_s1 <= MAIN_MEMORY ? text_color :
                        colors[127 - (index * 8) -: 8];
            col_s1 <= col;
            row_s1 <= row;
            valid_s1 <= running && col != 3'd5 && row_valid;
        end
    end

    // Stage 2: glyph bitmap lookup.
    wire glyph_bit = FREQ_GLYPHS ? frequency_pixel(char_s1, row_s1, col_s1)
                                 : glyph_pixel(char_s1, row_s1, col_s1);

    always @(posedge clk) begin
        if (reset) begin
            pixel_on <= 0;
            color <= 0;
        end else begin
            pixel_on <= valid_s1 && glyph_bit;
            color <= color_s1;
        end
    end

    function glyph_pixel;
        input [7:0] character_code;
        input [2:0] glyph_row;
        input [2:0] glyph_column;
        reg [34:0] bitmap;
        reg [4:0] row_bits;
        begin
            bitmap = glyph(character_code);
            case (glyph_row)
                3'd0: row_bits = bitmap[34:30];
                3'd1: row_bits = bitmap[29:25];
                3'd2: row_bits = bitmap[24:20];
                3'd3: row_bits = bitmap[19:15];
                3'd4: row_bits = bitmap[14:10];
                3'd5: row_bits = bitmap[9:5];
                3'd6: row_bits = bitmap[4:0];
                default: row_bits = 5'b0;
            endcase
            case (glyph_column)
                3'd0: glyph_pixel = row_bits[4];
                3'd1: glyph_pixel = row_bits[3];
                3'd2: glyph_pixel = row_bits[2];
                3'd3: glyph_pixel = row_bits[1];
                3'd4: glyph_pixel = row_bits[0];
                default: glyph_pixel = 1'b0;
            endcase
        end
    endfunction

    function frequency_pixel;
        input [7:0] character_code;
        input [2:0] glyph_row;
        input [2:0] glyph_column;
        reg [34:0] bitmap;
        reg [4:0] row_bits;
        begin
            bitmap = frequency_glyph(character_code);
            case (glyph_row)
                3'd0: row_bits = bitmap[34:30];
                3'd1: row_bits = bitmap[29:25];
                3'd2: row_bits = bitmap[24:20];
                3'd3: row_bits = bitmap[19:15];
                3'd4: row_bits = bitmap[14:10];
                3'd5: row_bits = bitmap[9:5];
                3'd6: row_bits = bitmap[4:0];
                default: row_bits = 5'b0;
            endcase
            case (glyph_column)
                3'd0: frequency_pixel = row_bits[4];
                3'd1: frequency_pixel = row_bits[3];
                3'd2: frequency_pixel = row_bits[2];
                3'd3: frequency_pixel = row_bits[1];
                3'd4: frequency_pixel = row_bits[0];
                default: frequency_pixel = 1'b0;
            endcase
        end
    endfunction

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
                default: glyph = 35'b00000000000000000000000000000000000;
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
