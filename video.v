`default_nettype none

module video(
    input wire clk,
    input wire reset,
    input wire [11:0] h_active,
    input wire [11:0] h_total,
    input wire [11:0] h_sync_start,
    input wire [11:0] h_sync_end,
    input wire h_sync_positive,
    input wire [11:0] v_active,
    input wire [11:0] v_total,
    input wire [11:0] v_sync_start,
    input wire [11:0] v_sync_end,
    input wire v_sync_positive,
    input wire [127:0] callsign,
    input wire [4:0] callsign_length,
    input wire [127:0] frequency,
    input wire [4:0] frequency_length,
    output reg hsync,
    output reg vsync,
    output reg active,
    output reg [23:0] rgb
);
    localparam [11:0] LOGO_CORNER_SIZE = 12'd120;
    localparam [11:0] LOGO_CENTER_SIZE = 12'd480;
    localparam [11:0] BOX_HEIGHT = 12'd136;
    localparam [11:0] FRAME_BORDER = 12'd3;
    localparam [11:0] CORNER_RADIUS = 12'd12;

    reg [11:0] x = 0;
    reg [11:0] y = 0;
    wire [11:0] logo_size = callsign_length == 0
                                ? LOGO_CENTER_SIZE : LOGO_CORNER_SIZE;
    wire [11:0] logo_left = callsign_length == 0
                                ? (h_active - logo_size) >> 1
                                : h_active - LOGO_CORNER_SIZE - 12'd16;
    wire [11:0] logo_top = callsign_length == 0
                               ? (v_active - logo_size) >> 1
                               : 12'd16;
    wire in_logo = (x >= logo_left && x < logo_left + logo_size &&
                    y >= logo_top && y < logo_top + logo_size &&
                    x < h_active && y < v_active);
    wire [7:0] logo_x = callsign_length == 0
                            ? (x - logo_left) >> 1 : (x - logo_left) << 1;
    wire [7:0] logo_y = callsign_length == 0
                            ? (y - logo_top) >> 1 : (y - logo_top) << 1;
    wire [15:0] logo_address = logo_y * 240 + logo_x;
    (* ram_style = "block" *) reg [5:0] pixels [0:57599];
    reg [23:0] palette [0:63];
    reg [5:0] pixel;
    reg logo_active = 0;

    wire [3:0] font_scale = (callsign_length != 0 &&
                             callsign_length * 12'd72 + 12'd32 <= h_active)
                                ? 4'd12 : 4'd6;
    wire [11:0] box_width_2x = callsign_length * 12'd72 + 12'd32;
    wire [11:0] box_width_1x = callsign_length * 12'd36 + 12'd32;
    wire [11:0] text_width_2x = callsign_length * 12'd72;
    wire [11:0] text_width_1x = callsign_length * 12'd36;
    wire [11:0] glyph_height = font_scale == 4'd12 ? 12'd84 : 12'd42;
    wire [11:0] box_width = font_scale == 4'd12 ? box_width_2x : box_width_1x;
    wire [11:0] text_width = font_scale == 4'd12 ? text_width_2x : text_width_1x;
    wire [11:0] box_left = (h_active - box_width) >> 1;
    wire [11:0] box_top = (v_active - BOX_HEIGHT) >> 1;
    wire [11:0] box_x = x - box_left;
    wire [11:0] box_y = y - box_top;
    wire [11:0] box_right_x = box_width - 1'b1 - box_x;
    wire [11:0] box_bottom_y = BOX_HEIGHT - 1'b1 - box_y;
    wire in_box_rect = callsign_length != 0 &&
                       x >= box_left && x < box_left + box_width &&
                       y >= box_top && y < box_top + BOX_HEIGHT &&
                       x < h_active && y < v_active;
    wire in_top_left = box_x < CORNER_RADIUS && box_y < CORNER_RADIUS &&
                       box_x < corner_start(box_y[3:0]);
    wire in_top_right = box_right_x < CORNER_RADIUS && box_y < CORNER_RADIUS &&
                        box_right_x < corner_start(box_y[3:0]);
    wire in_bottom_left = box_x < CORNER_RADIUS && box_bottom_y < CORNER_RADIUS &&
                          box_x < corner_start(box_bottom_y[3:0]);
    wire in_bottom_right = box_right_x < CORNER_RADIUS && box_bottom_y < CORNER_RADIUS &&
                           box_right_x < corner_start(box_bottom_y[3:0]);
    wire in_rounded_box = in_box_rect && !in_top_left && !in_top_right &&
                          !in_bottom_left && !in_bottom_right;
    wire box_border = in_rounded_box &&
                      (box_x < FRAME_BORDER || box_right_x < FRAME_BORDER ||
                       box_y < FRAME_BORDER || box_bottom_y < FRAME_BORDER);

    wire [11:0] text_x = box_left + 12'd16;
    wire [11:0] text_y = box_top + ((BOX_HEIGHT - glyph_height) >> 1);
    wire [11:0] text_relative_x = x - text_x;
    wire [11:0] text_relative_y = y - text_y;
    wire [4:0] character_index_2x = text_relative_x / 12'd72;
    wire [4:0] character_index_1x = text_relative_x / 12'd36;
    wire [2:0] character_column_2x = (text_relative_x % 12'd72) / 12'd12;
    wire [2:0] character_column_1x = (text_relative_x % 12'd36) / 12'd6;
    wire [2:0] character_row_2x = text_relative_y / 12'd12;
    wire [2:0] character_row_1x = text_relative_y / 12'd6;
    wire [4:0] character_index = font_scale == 4'd12
                                   ? character_index_2x : character_index_1x;
    wire [2:0] character_column = font_scale == 4'd12
                                    ? character_column_2x : character_column_1x;
    wire [2:0] character_row = font_scale == 4'd12
                                ? character_row_2x : character_row_1x;
    wire [7:0] character = character_index < 16
                              ? callsign[127 - (character_index * 8) -: 8]
                              : 8'h20;
    wire [34:0] character_bitmap = glyph(character);
    wire in_text = x >= text_x &&
                   x < text_x + text_width &&
                   y >= text_y && y < text_y + glyph_height &&
                   character_index < callsign_length &&
                   character_column < 5 && character_row < 7 &&
                   character_bitmap[34 - character_row * 5 - character_column];

    wire [3:0] frequency_pixel_size = font_scale == 4'd12 ? 4'd6 : 4'd3;
    wire [11:0] frequency_text_height = font_scale == 4'd12 ? 12'd42 : 12'd21;
    wire [11:0] frequency_advance_2x = frequency_length * 12'd36;
    wire [11:0] frequency_advance_1x = frequency_length * 12'd18;
    wire [11:0] frequency_width = font_scale == 4'd12
                                    ? frequency_advance_2x : frequency_advance_1x;
    wire [11:0] frequency_left = (h_active - frequency_width) >> 1;
    wire [11:0] frequency_top = box_top + BOX_HEIGHT + 12'd12;
    wire [11:0] frequency_x = x - frequency_left;
    wire [11:0] frequency_y = y - frequency_top;
    wire [4:0] frequency_index_2x = frequency_x / 12'd36;
    wire [4:0] frequency_index_1x = frequency_x / 12'd18;
    wire [2:0] frequency_column_2x = (frequency_x % 12'd36) / 12'd6;
    wire [2:0] frequency_column_1x = (frequency_x % 12'd18) / 12'd3;
    wire [2:0] frequency_row_2x = frequency_y / 12'd6;
    wire [2:0] frequency_row_1x = frequency_y / 12'd3;
    wire [4:0] frequency_index = font_scale == 4'd12
                                   ? frequency_index_2x : frequency_index_1x;
    wire [2:0] frequency_column = font_scale == 4'd12
                                    ? frequency_column_2x : frequency_column_1x;
    wire [2:0] frequency_row = font_scale == 4'd12
                                ? frequency_row_2x : frequency_row_1x;
    wire [7:0] frequency_character = frequency_index < 16
                                      ? frequency[127 - (frequency_index * 8) -: 8]
                                      : 8'h20;
    wire [34:0] frequency_bitmap = frequency_glyph(frequency_character);
    wire in_frequency = frequency_length != 0 &&
                        x >= frequency_left && x < frequency_left + frequency_width &&
                        y >= frequency_top &&
                        y < frequency_top + frequency_text_height &&
                        x < h_active && y < v_active &&
                        frequency_index < frequency_length &&
                        frequency_column < 5 && frequency_row < 7 &&
                        frequency_bitmap[34 - frequency_row * 5 - frequency_column];

    reg border_stage = 0;
    reg fill_stage = 0;
    reg text_stage = 0;
    reg frequency_stage = 0;
    reg hsync_stage = 1;
    reg vsync_stage = 1;
    reg active_stage = 0;

    function [3:0] corner_start;
        input [3:0] row;
        begin
            case (row)
                4'd4: corner_start = 4'd11;
                4'd5: corner_start = 4'd10;
                4'd6: corner_start = 4'd9;
                4'd7: corner_start = 4'd8;
                4'd8: corner_start = 4'd7;
                4'd9: corner_start = 4'd6;
                4'd10: corner_start = 4'd5;
                4'd11: corner_start = 4'd3;
                default: corner_start = 4'd12;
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

    initial begin
        $readmemh("logo.mem", pixels);
        $readmemh("palette.mem", palette);
    end

    always @(posedge clk) begin
        if (reset) begin
            x <= 0;
            y <= 0;
            hsync <= 1;
            vsync <= 1;
            active <= 0;
            rgb <= 0;
            logo_active <= 0;
            border_stage <= 0;
            fill_stage <= 0;
            text_stage <= 0;
            frequency_stage <= 0;
            hsync_stage <= 1;
            vsync_stage <= 1;
            active_stage <= 0;
        end else begin
            if (x == h_total - 1'b1) begin
                x <= 0;
                y <= y == v_total - 1'b1 ? 0 : y + 1'b1;
            end else begin
                x <= x + 1'b1;
            end
            hsync_stage <= (x >= h_sync_start && x < h_sync_end) == h_sync_positive;
            vsync_stage <= (y >= v_sync_start && y < v_sync_end) == v_sync_positive;
            active_stage <= x < h_active && y < v_active;
            hsync <= hsync_stage;
            vsync <= vsync_stage;
            active <= active_stage;
            rgb <= text_stage ? 24'hffffff :
                   frequency_stage ? 24'h4080ff :
                   border_stage ? 24'h909090 :
                   fill_stage ? 24'h202020 :
                   logo_active ? palette[pixel] : 24'h000000;
            logo_active <= in_logo;
            border_stage <= box_border;
            fill_stage <= in_rounded_box && !box_border;
            text_stage <= in_text;
            frequency_stage <= in_frequency;
            if (in_logo)
                pixel <= pixels[logo_address];
        end
    end
endmodule

`default_nettype wire
