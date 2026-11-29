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
    input wire [127:0] callsign_colors,
    input wire [127:0] frequency,
    input wire [4:0] frequency_length,
    input wire [23:0] frequency_color,
    output reg hsync,
    output reg vsync,
    output reg active,
    output reg [23:0] rgb
);
    localparam [11:0] LOGO_CORNER_SIZE = 12'd150;
    localparam [11:0] LOGO_CENTER_SIZE = 12'd600;
    localparam [11:0] BOX_HEIGHT = 12'd160;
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
    wire [11:0] logo_relative_x = x - logo_left;
    wire [11:0] logo_relative_y = y - logo_top;
    wire logo_corner_mode = callsign_length != 0;
    `include "logo_size.vh"
    (* ram_style = "block" *) reg [15:0] logo_rom [0:LOGO_ROM_WORDS-1];
    (* ram_style = "block" *) reg [5:0] line_pixels [0:2047];
    reg [23:0] palette [0:63];
    reg [5:0] pixel;

    // Decode the following scanline while the current scanline is displayed.
    // Row pointers occupy words 0..749; runs are {length[9:0], index[5:0]}.
    localparam [2:0] DEC_IDLE = 0, DEC_POINTER_WAIT = 1,
                     DEC_POINTER = 2, DEC_RUN_WAIT = 3,
                     DEC_RUN = 4, DEC_WRITE = 5;
    reg [2:0] decoder_state = DEC_IDLE;
    reg [15:0] rom_address = 0;
    reg [15:0] rom_data;
    reg [9:0] run_remaining = 0;
    reg [5:0] run_color = 0;
    reg [9:0] write_x = 0;
    reg write_bank = 0;
    reg display_bank = 0;
    reg [11:0] decode_y = 0;
    reg decode_corner = 0;
    reg [11:0] line_y0 = 0, line_y1 = 0;
    reg line_corner0 = 0, line_corner1 = 0;
    reg line_valid0 = 0, line_valid1 = 0;
    wire [11:0] next_y = y == v_total - 1'b1 ? 12'd0 : y + 1'b1;
    wire next_logo_row = next_y >= logo_top &&
                         next_y < logo_top + logo_size &&
                         next_y < v_active;
    wire line_valid = display_bank
        ? line_valid1 && line_y1 == y && line_corner1 == logo_corner_mode
        : line_valid0 && line_y0 == y && line_corner0 == logo_corner_mode;

    always @(posedge clk) begin
        rom_data <= logo_rom[rom_address];
        if (!reset && decoder_state == DEC_WRITE)
            line_pixels[{write_bank, write_x}] <= run_color;
    end

    always @(posedge clk) begin
        if (reset) begin
            decoder_state <= DEC_IDLE;
            display_bank <= 0;
            line_valid0 <= 0;
            line_valid1 <= 0;
        end else begin
            if (x == h_total - 1'b1)
                display_bank <= ~display_bank;
            if (x == 0) begin
                // Invalidate before writing, so an incomplete row is never shown.
                if (display_bank)
                    line_valid0 <= 0;
                else
                    line_valid1 <= 0;
                decoder_state <= DEC_IDLE;
                if (next_logo_row) begin
                    rom_address <= (logo_corner_mode ? 16'd600 : 16'd0) +
                                   (next_y - logo_top);
                    decode_y <= next_y;
                    decode_corner <= logo_corner_mode;
                    write_bank <= ~display_bank;
                    write_x <= 0;
                    decoder_state <= DEC_POINTER_WAIT;
                end
            end else begin
                case (decoder_state)
                    DEC_POINTER_WAIT: decoder_state <= DEC_POINTER;
                    DEC_POINTER: begin
                        rom_address <= rom_data;
                        decoder_state <= DEC_RUN_WAIT;
                    end
                    DEC_RUN_WAIT: decoder_state <= DEC_RUN;
                    DEC_RUN: begin
                        run_remaining <= rom_data[15:6];
                        run_color <= rom_data[5:0];
                        rom_address <= rom_address + 1'b1;
                        decoder_state <= DEC_WRITE;
                    end
                    DEC_WRITE: begin
                        write_x <= write_x + 1'b1;
                        run_remaining <= run_remaining - 1'b1;
                        if (write_x == (decode_corner ? 10'd149 : 10'd599)) begin
                            if (write_bank) begin
                                line_y1 <= decode_y;
                                line_corner1 <= decode_corner;
                                line_valid1 <= 1;
                            end else begin
                                line_y0 <= decode_y;
                                line_corner0 <= decode_corner;
                                line_valid0 <= 1;
                            end
                            decoder_state <= DEC_IDLE;
                        end else if (run_remaining == 1) begin
                            decoder_state <= DEC_RUN;
                        end
                    end
                    default: decoder_state <= DEC_IDLE;
                endcase
            end
        end
    end

    wire [4:0] font_scale = (callsign_length != 0 &&
                             callsign_length * 12'd96 + 12'd32 <= h_active)
                                ? 5'd16 : 5'd8;
    wire [11:0] box_width_2x = callsign_length * 12'd96 + 12'd32;
    wire [11:0] box_width_1x = callsign_length * 12'd48 + 12'd32;
    wire [11:0] text_width_2x = callsign_length * 12'd96;
    wire [11:0] text_width_1x = callsign_length * 12'd48;
    wire [11:0] glyph_height = font_scale == 5'd16 ? 12'd112 : 12'd56;
    wire [11:0] box_width = font_scale == 5'd16 ? box_width_2x : box_width_1x;
    wire [11:0] text_width = font_scale == 5'd16 ? text_width_2x : text_width_1x;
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
    wire [7:0] character_units_2x = text_relative_x[11:4];
    wire [8:0] character_units_1x = text_relative_x[11:3];
    wire [4:0] character_index_2x = character_units_2x / 8'd6;
    wire [4:0] character_index_1x = character_units_1x / 9'd6;
    wire [2:0] character_column_2x = character_units_2x % 8'd6;
    wire [2:0] character_column_1x = character_units_1x % 9'd6;
    wire [2:0] character_row_2x = text_relative_y[6:4];
    wire [2:0] character_row_1x = text_relative_y[5:3];
    wire [4:0] character_index = font_scale == 5'd16
                                   ? character_index_2x : character_index_1x;
    wire [2:0] character_column = font_scale == 5'd16
                                    ? character_column_2x : character_column_1x;
    wire [2:0] character_row = font_scale == 5'd16
                                ? character_row_2x : character_row_1x;
    wire [7:0] character = character_index < 16
                              ? callsign[127 - (character_index * 8) -: 8]
                              : 8'h20;
    wire in_text_area = x >= text_x &&
                        x < text_x + text_width &&
                        y >= text_y && y < text_y + glyph_height;
    wire in_text_bounds = in_text_area &&
                          character_index < callsign_length &&
                          character_column < 5 && character_row < 7;
    wire in_text = in_text_bounds &&
                   glyph_pixel(character, character_row, character_column);

    wire [3:0] frequency_pixel_size = font_scale == 5'd16 ? 4'd8 : 4'd4;
    wire [11:0] frequency_text_height = font_scale == 5'd16 ? 12'd56 : 12'd28;
    wire [11:0] frequency_advance_2x = frequency_length * 12'd48;
    wire [11:0] frequency_advance_1x = frequency_length * 12'd24;
    wire [11:0] frequency_width = font_scale == 5'd16
                                    ? frequency_advance_2x : frequency_advance_1x;
    wire [11:0] frequency_left = (h_active - frequency_width) >> 1;
    wire [11:0] frequency_top = box_top + BOX_HEIGHT + (frequency_text_height >> 1);
    wire [11:0] frequency_x = x - frequency_left;
    wire [11:0] frequency_y = y - frequency_top;
    wire [8:0] frequency_units_2x = frequency_x[11:3];
    wire [9:0] frequency_units_1x = frequency_x[11:2];
    wire [4:0] frequency_index_2x = frequency_units_2x / 9'd6;
    wire [4:0] frequency_index_1x = frequency_units_1x / 10'd6;
    wire [2:0] frequency_column_2x = frequency_units_2x % 9'd6;
    wire [2:0] frequency_column_1x = frequency_units_1x % 10'd6;
    wire [2:0] frequency_row_2x = frequency_y[5:3];
    wire [2:0] frequency_row_1x = frequency_y[4:2];
    wire [4:0] frequency_index = font_scale == 5'd16
                                   ? frequency_index_2x : frequency_index_1x;
    wire [2:0] frequency_column = font_scale == 5'd16
                                    ? frequency_column_2x : frequency_column_1x;
    wire [2:0] frequency_row = font_scale == 5'd16
                                ? frequency_row_2x : frequency_row_1x;
    wire [7:0] frequency_character = frequency_index < 16
                                      ? frequency[127 - (frequency_index * 8) -: 8]
                                      : 8'h20;
    wire in_frequency_area = frequency_length != 0 &&
                             x >= frequency_left &&
                             x < frequency_left + frequency_width &&
                             y >= frequency_top &&
                             y < frequency_top + frequency_text_height &&
                             x < h_active && y < v_active;
    wire in_frequency_bounds = in_frequency_area &&
                               frequency_index < frequency_length &&
                               frequency_column < 5 && frequency_row < 7;
    wire in_frequency = in_frequency_bounds &&
                        frequency_pixel(frequency_character, frequency_row,
                                        frequency_column);

    reg border_stage = 0;
    reg fill_stage = 0;
    reg border_stage2 = 0;
    reg fill_stage2 = 0;
    reg text_stage = 0;
    reg frequency_stage = 0;
    reg [23:0] frequency_color_pipe [0:9];
    integer color_stage_index;
    reg [7:0] character_stage = 0;
    reg [2:0] character_row_stage = 0;
    reg [2:0] character_column_stage = 0;
    reg text_valid_stage = 0;
    reg [11:0] text_relative_x_stage0 = 0;
    reg [11:0] text_relative_y_stage0 = 0;
    reg text_bounds_stage0 = 0;
    reg [127:0] callsign_stage0 = 0;
    reg [4:0] callsign_length_stage0 = 0;
    reg font_scale_16_stage0 = 0;
    reg [127:0] callsign_stage1 = 0;
    reg [127:0] callsign_stage2 = 0;
    reg [127:0] callsign_colors_stage0 = 0;
    reg [127:0] callsign_colors_stage1 = 0;
    reg [127:0] callsign_colors_stage2 = 0;
    reg [7:0] character_color_stage = 0;
    reg [7:0] text_color_stage = 0;
    reg [7:0] text_color_stage2 = 0;
    reg [7:0] text_color_stage3 = 0;
    reg [7:0] text_color_stage4 = 0;
    reg [7:0] text_color_stage5 = 0;
    reg [7:0] text_color_stage6 = 0;
    reg [6:0] character_units_stage1 = 0;
    reg [2:0] character_row_units_stage1 = 0;
    reg text_bounds_stage1 = 0;
    reg [4:0] callsign_length_stage1 = 0;
    reg [4:0] callsign_length_stage2 = 0;
    reg [4:0] character_index_stage1 = 0;
    reg [2:0] character_row_stage1 = 0;
    reg [2:0] character_column_stage1 = 0;
    reg text_valid_stage1 = 0;
    reg [7:0] frequency_character_stage = 0;
    reg [2:0] frequency_row_stage = 0;
    reg [2:0] frequency_column_stage = 0;
    reg frequency_valid_stage = 0;
    reg [11:0] frequency_x_stage0 = 0;
    reg [11:0] frequency_y_stage0 = 0;
    reg frequency_bounds_stage0 = 0;
    reg [127:0] frequency_stage0 = 0;
    reg [4:0] frequency_length_stage0 = 0;
    reg frequency_font_scale_16_stage0 = 0;
    reg [127:0] frequency_data_stage1 = 0;
    reg [127:0] frequency_data_stage2 = 0;
    reg [6:0] frequency_units_stage1 = 0;
    reg [2:0] frequency_row_units_stage1 = 0;
    reg frequency_bounds_stage1 = 0;
    reg [4:0] frequency_length_stage1 = 0;
    reg [4:0] frequency_length_stage2 = 0;
    reg [4:0] frequency_index_stage1 = 0;
    reg [2:0] frequency_row_stage1 = 0;
    reg [2:0] frequency_column_stage1 = 0;
    reg frequency_valid_stage1 = 0;
    wire [4:0] character_index_from_units = character_units_stage1 / 7'd6;
    wire [2:0] character_column_from_units = character_units_stage1 % 7'd6;
    wire text_valid_from_units = text_bounds_stage1 &&
                                 character_row_units_stage1 < 7;
    wire [4:0] frequency_index_from_units = frequency_units_stage1 / 7'd6;
    wire [2:0] frequency_column_from_units = frequency_units_stage1 % 7'd6;
    wire frequency_valid_from_units = frequency_bounds_stage1 &&
                                      frequency_row_units_stage1 < 7;
    reg [10:0] logo_address_stage = 0;
    reg [9:0] logo_x_stage = 0;
    reg logo_bank_stage = 0;
    reg logo_active_stage = 0;
    reg [9:0] logo_x_stage2 = 0;
    reg logo_bank_stage2 = 0;
    reg [9:0] logo_x_stage3 = 0;
    reg logo_bank_stage3 = 0;
    reg [10:0] logo_address_calc_stage = 0;
    reg logo_active_stage2 = 0;
    reg logo_active_stage3 = 0;
    reg logo_active_stage4 = 0;
    reg logo_active_stage5 = 0;
    reg logo_active_stage6 = 0;
    reg hsync_stage = 1;
    reg vsync_stage = 1;
    reg active_stage = 0;
    reg hsync_stage2 = 1;
    reg vsync_stage2 = 1;
    reg active_stage2 = 0;
    reg hsync_stage3 = 1;
    reg vsync_stage3 = 1;
    reg active_stage3 = 0;
    reg hsync_stage4 = 1;
    reg vsync_stage4 = 1;
    reg active_stage4 = 0;
    reg hsync_stage5 = 1;
    reg vsync_stage5 = 1;
    reg active_stage5 = 0;
    reg hsync_stage6 = 1;
    reg vsync_stage6 = 1;
    reg active_stage6 = 0;
    reg hsync_stage7 = 1;
    reg vsync_stage7 = 1;
    reg active_stage7 = 0;
    reg hsync_stage8 = 1;
    reg vsync_stage8 = 1;
    reg active_stage8 = 0;
    reg hsync_stage9 = 1;
    reg vsync_stage9 = 1;
    reg active_stage9 = 0;
    reg hsync_stage10 = 1;
    reg vsync_stage10 = 1;
    reg active_stage10 = 0;
    reg border_stage3 = 0;
    reg fill_stage3 = 0;
    reg border_stage4 = 0;
    reg fill_stage4 = 0;
    reg text_stage2 = 0;
    reg frequency_stage2 = 0;
    reg text_stage3 = 0;
    reg frequency_stage3 = 0;
    reg border_stage5 = 0;
    reg fill_stage5 = 0;
    reg border_stage6 = 0;
    reg fill_stage6 = 0;
    reg border_stage7 = 0;
    reg fill_stage7 = 0;
    reg border_stage8 = 0;
    reg fill_stage8 = 0;
    reg border_stage9 = 0;
    reg fill_stage9 = 0;
    reg border_stage10 = 0;
    reg fill_stage10 = 0;
    reg [5:0] pixel_delay = 0;
    reg [5:0] pixel_delay2 = 0;
    reg [5:0] pixel_delay3 = 0;
    reg [5:0] pixel_delay4 = 0;
    reg logo_active_stage7 = 0;
    reg logo_active_stage8 = 0;
    reg logo_active_stage9 = 0;
    reg logo_active_stage10 = 0;
    reg text_stage4 = 0;
    reg frequency_stage4 = 0;
    reg text_stage5 = 0;
    reg frequency_stage5 = 0;
    reg text_stage6 = 0;
    reg frequency_stage6 = 0;

    function glyph_pixel;
        input [7:0] character_code;
        input [2:0] row;
        input [2:0] column;
        reg [34:0] bitmap;
        reg [4:0] row_bits;
        begin
            bitmap = glyph(character_code);
            case (row)
                3'd0: row_bits = bitmap[34:30];
                3'd1: row_bits = bitmap[29:25];
                3'd2: row_bits = bitmap[24:20];
                3'd3: row_bits = bitmap[19:15];
                3'd4: row_bits = bitmap[14:10];
                3'd5: row_bits = bitmap[9:5];
                3'd6: row_bits = bitmap[4:0];
                default: row_bits = 5'b0;
            endcase
            case (column)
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
        input [2:0] row;
        input [2:0] column;
        reg [34:0] bitmap;
        reg [4:0] row_bits;
        begin
            bitmap = frequency_glyph(character_code);
            case (row)
                3'd0: row_bits = bitmap[34:30];
                3'd1: row_bits = bitmap[29:25];
                3'd2: row_bits = bitmap[24:20];
                3'd3: row_bits = bitmap[19:15];
                3'd4: row_bits = bitmap[14:10];
                3'd5: row_bits = bitmap[9:5];
                3'd6: row_bits = bitmap[4:0];
                default: row_bits = 5'b0;
            endcase
            case (column)
                3'd0: frequency_pixel = row_bits[4];
                3'd1: frequency_pixel = row_bits[3];
                3'd2: frequency_pixel = row_bits[2];
                3'd3: frequency_pixel = row_bits[1];
                3'd4: frequency_pixel = row_bits[0];
                default: frequency_pixel = 1'b0;
            endcase
        end
    endfunction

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
        $readmemh("logo.mem", logo_rom);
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
            border_stage <= 0;
            fill_stage <= 0;
            border_stage2 <= 0;
            fill_stage2 <= 0;
            text_stage <= 0;
            frequency_stage <= 0;
            for (color_stage_index = 0; color_stage_index < 10; color_stage_index = color_stage_index + 1)
                frequency_color_pipe[color_stage_index] <= 0;
            character_stage <= 0;
            character_row_stage <= 0;
            character_column_stage <= 0;
            text_valid_stage <= 0;
            text_relative_x_stage0 <= 0;
            text_relative_y_stage0 <= 0;
            text_bounds_stage0 <= 0;
            callsign_stage0 <= 0;
            callsign_length_stage0 <= 0;
            font_scale_16_stage0 <= 0;
            callsign_stage1 <= 0;
            callsign_stage2 <= 0;
            callsign_colors_stage0 <= 0;
            callsign_colors_stage1 <= 0;
            callsign_colors_stage2 <= 0;
            character_color_stage <= 0;
            text_color_stage <= 0;
            text_color_stage2 <= 0;
            text_color_stage3 <= 0;
            text_color_stage4 <= 0;
            text_color_stage5 <= 0;
            text_color_stage6 <= 0;
            character_units_stage1 <= 0;
            character_row_units_stage1 <= 0;
            text_bounds_stage1 <= 0;
            callsign_length_stage1 <= 0;
            callsign_length_stage2 <= 0;
            character_index_stage1 <= 0;
            character_row_stage1 <= 0;
            character_column_stage1 <= 0;
            text_valid_stage1 <= 0;
            frequency_character_stage <= 0;
            frequency_row_stage <= 0;
            frequency_column_stage <= 0;
            frequency_valid_stage <= 0;
            frequency_x_stage0 <= 0;
            frequency_y_stage0 <= 0;
            frequency_bounds_stage0 <= 0;
            frequency_stage0 <= 0;
            frequency_length_stage0 <= 0;
            frequency_font_scale_16_stage0 <= 0;
            frequency_data_stage1 <= 0;
            frequency_data_stage2 <= 0;
            frequency_units_stage1 <= 0;
            frequency_row_units_stage1 <= 0;
            frequency_bounds_stage1 <= 0;
            frequency_length_stage1 <= 0;
            frequency_length_stage2 <= 0;
            frequency_index_stage1 <= 0;
            frequency_row_stage1 <= 0;
            frequency_column_stage1 <= 0;
            frequency_valid_stage1 <= 0;
            logo_address_stage <= 0;
            logo_x_stage <= 0;
            logo_bank_stage <= 0;
            logo_active_stage <= 0;
            logo_x_stage2 <= 0;
            logo_bank_stage2 <= 0;
            logo_x_stage3 <= 0;
            logo_bank_stage3 <= 0;
            logo_address_calc_stage <= 0;
            logo_active_stage2 <= 0;
            logo_active_stage3 <= 0;
            logo_active_stage4 <= 0;
            logo_active_stage5 <= 0;
            logo_active_stage6 <= 0;
            hsync_stage <= 1;
            vsync_stage <= 1;
            active_stage <= 0;
            hsync_stage2 <= 1;
            vsync_stage2 <= 1;
            active_stage2 <= 0;
            hsync_stage3 <= 1;
            vsync_stage3 <= 1;
            active_stage3 <= 0;
            hsync_stage4 <= 1;
            vsync_stage4 <= 1;
            active_stage4 <= 0;
            hsync_stage5 <= 1;
            vsync_stage5 <= 1;
            active_stage5 <= 0;
            hsync_stage6 <= 1;
            vsync_stage6 <= 1;
            active_stage6 <= 0;
            hsync_stage7 <= 1;
            vsync_stage7 <= 1;
            active_stage7 <= 0;
            hsync_stage8 <= 1;
            vsync_stage8 <= 1;
            active_stage8 <= 0;
            hsync_stage9 <= 1;
            vsync_stage9 <= 1;
            active_stage9 <= 0;
            hsync_stage10 <= 1;
            vsync_stage10 <= 1;
            active_stage10 <= 0;
            border_stage3 <= 0;
            fill_stage3 <= 0;
            border_stage4 <= 0;
            fill_stage4 <= 0;
            text_stage2 <= 0;
            frequency_stage2 <= 0;
            text_stage3 <= 0;
            frequency_stage3 <= 0;
            border_stage5 <= 0;
            fill_stage5 <= 0;
            border_stage6 <= 0;
            fill_stage6 <= 0;
            border_stage7 <= 0;
            fill_stage7 <= 0;
            border_stage8 <= 0;
            fill_stage8 <= 0;
            border_stage9 <= 0;
            fill_stage9 <= 0;
            border_stage10 <= 0;
            fill_stage10 <= 0;
            pixel_delay <= 0;
            pixel_delay2 <= 0;
            pixel_delay3 <= 0;
            pixel_delay4 <= 0;
            logo_active_stage7 <= 0;
            logo_active_stage8 <= 0;
            logo_active_stage9 <= 0;
            logo_active_stage10 <= 0;
            text_stage4 <= 0;
            frequency_stage4 <= 0;
            text_stage5 <= 0;
            frequency_stage5 <= 0;
            text_stage6 <= 0;
            frequency_stage6 <= 0;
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
            hsync_stage2 <= hsync_stage;
            vsync_stage2 <= vsync_stage;
            active_stage2 <= active_stage;
            hsync_stage3 <= hsync_stage2;
            vsync_stage3 <= vsync_stage2;
            active_stage3 <= active_stage2;
            hsync_stage4 <= hsync_stage3;
            vsync_stage4 <= vsync_stage3;
            active_stage4 <= active_stage3;
            hsync_stage5 <= hsync_stage4;
            vsync_stage5 <= vsync_stage4;
            active_stage5 <= active_stage4;
            hsync_stage6 <= hsync_stage5;
            vsync_stage6 <= vsync_stage5;
            active_stage6 <= active_stage5;
            hsync_stage7 <= hsync_stage6;
            vsync_stage7 <= vsync_stage6;
            active_stage7 <= active_stage6;
            hsync_stage8 <= hsync_stage7;
            vsync_stage8 <= vsync_stage7;
            active_stage8 <= active_stage7;
            hsync_stage9 <= hsync_stage8;
            vsync_stage9 <= vsync_stage8;
            active_stage9 <= active_stage8;
            hsync_stage10 <= hsync_stage9;
            vsync_stage10 <= vsync_stage9;
            active_stage10 <= active_stage9;
            hsync <= hsync_stage10;
            vsync <= vsync_stage10;
            active <= active_stage10;
            rgb <= text_stage6 ? {text_color_stage6[7:5], text_color_stage6[7:5], text_color_stage6[7:6],
                                  text_color_stage6[4:2], text_color_stage6[4:2], text_color_stage6[4:3],
                                  {4{text_color_stage6[1:0]}}} :
                   frequency_stage6 ? frequency_color_pipe[9] :
                   border_stage10 ? 24'h909090 :
                   fill_stage10 ? 24'h202020 :
                   logo_active_stage10 ? palette[pixel_delay4] : 24'h000000;
            border_stage2 <= border_stage;
            fill_stage2 <= fill_stage;
            border_stage3 <= border_stage2;
            fill_stage3 <= fill_stage2;
            border_stage4 <= border_stage3;
            fill_stage4 <= fill_stage3;
            border_stage5 <= border_stage4;
            fill_stage5 <= fill_stage4;
            border_stage6 <= border_stage5;
            fill_stage6 <= fill_stage5;
            border_stage7 <= border_stage6;
            fill_stage7 <= fill_stage6;
            border_stage8 <= border_stage7;
            fill_stage8 <= fill_stage7;
            border_stage9 <= border_stage8;
            fill_stage9 <= fill_stage8;
            border_stage10 <= border_stage9;
            fill_stage10 <= fill_stage9;
            text_stage <= text_valid_stage &&
                          glyph_pixel(character_stage, character_row_stage,
                                      character_column_stage);
            frequency_stage <= frequency_valid_stage &&
                               frequency_pixel(frequency_character_stage,
                                               frequency_row_stage,
                                               frequency_column_stage);
            frequency_color_pipe[0] <= frequency_color;
            for (color_stage_index = 1; color_stage_index < 10; color_stage_index = color_stage_index + 1)
                frequency_color_pipe[color_stage_index] <= frequency_color_pipe[color_stage_index - 1];
            text_stage2 <= text_stage;
            frequency_stage2 <= frequency_stage;
            text_stage3 <= text_stage2;
            frequency_stage3 <= frequency_stage2;
            text_stage4 <= text_stage3;
            frequency_stage4 <= frequency_stage3;
            text_stage5 <= text_stage4;
            frequency_stage5 <= frequency_stage4;
            text_stage6 <= text_stage5;
            text_color_stage <= character_color_stage;
            text_color_stage2 <= text_color_stage;
            text_color_stage3 <= text_color_stage2;
            text_color_stage4 <= text_color_stage3;
            text_color_stage5 <= text_color_stage4;
            text_color_stage6 <= text_color_stage5;
            frequency_stage6 <= frequency_stage5;
            logo_x_stage2 <= logo_x_stage;
            logo_bank_stage2 <= logo_bank_stage;
            logo_active_stage2 <= logo_active_stage;
            logo_x_stage3 <= logo_x_stage2;
            logo_bank_stage3 <= logo_bank_stage2;
            logo_active_stage3 <= logo_active_stage2;
            logo_address_calc_stage <= {logo_bank_stage3, logo_x_stage3};
            logo_active_stage4 <= logo_active_stage3;
            logo_address_stage <= logo_address_calc_stage;
            logo_active_stage5 <= logo_active_stage4;
            // Address and enable both describe stage 5; the RAM result is stage 6.
            if (logo_active_stage5)
                pixel <= line_pixels[logo_address_stage];
            pixel_delay <= pixel;
            pixel_delay2 <= pixel_delay;
            pixel_delay3 <= pixel_delay2;
            pixel_delay4 <= pixel_delay3;
            logo_active_stage7 <= logo_active_stage6;
            logo_active_stage8 <= logo_active_stage7;
            logo_active_stage9 <= logo_active_stage8;
            logo_active_stage10 <= logo_active_stage9;
            logo_active_stage6 <= logo_active_stage5;
            logo_active_stage <= in_logo && line_valid;
            logo_x_stage <= in_logo ? logo_relative_x[9:0] : 10'd0;
            logo_bank_stage <= display_bank;
            border_stage <= box_border;
            fill_stage <= in_rounded_box && !box_border;
            text_relative_x_stage0 <= in_text_area ? text_relative_x : 12'd0;
            text_relative_y_stage0 <= in_text_area ? text_relative_y : 12'd0;
            text_bounds_stage0 <= in_text_area;
            callsign_stage0 <= callsign;
            callsign_colors_stage0 <= callsign_colors;
            callsign_length_stage0 <= callsign_length;
            font_scale_16_stage0 <= font_scale == 5'd16;
            callsign_stage1 <= callsign_stage0;
            callsign_colors_stage1 <= callsign_colors_stage0;
            character_units_stage1 <= font_scale_16_stage0
                                          ? text_relative_x_stage0[10:4]
                                          : text_relative_x_stage0[9:3];
            character_row_units_stage1 <= font_scale_16_stage0
                                              ? text_relative_y_stage0[6:4]
                                              : text_relative_y_stage0[5:3];
            text_bounds_stage1 <= text_bounds_stage0;
            callsign_length_stage1 <= callsign_length_stage0;
            callsign_length_stage2 <= callsign_length_stage1;
            callsign_stage2 <= callsign_stage1;
            callsign_colors_stage2 <= callsign_colors_stage1;
            character_index_stage1 <= character_index_from_units;
            character_row_stage1 <= character_row_units_stage1;
            character_column_stage1 <= character_column_from_units;
            text_valid_stage1 <= text_valid_from_units;
            character_stage <= character_index_stage1 < 16
                ? callsign_stage2[127 - (character_index_stage1 * 8) -: 8]
                : 8'h20;
            character_color_stage <= character_index_stage1 < 16
                ? callsign_colors_stage2[127 - (character_index_stage1 * 8) -: 8]
                : 8'hff;
            character_row_stage <= character_row_stage1;
            character_column_stage <= character_column_stage1;
            text_valid_stage <= text_valid_stage1 &&
                                character_index_stage1 < callsign_length_stage2 &&
                                character_column_stage1 < 5;
            frequency_x_stage0 <= in_frequency_area ? frequency_x : 12'd0;
            frequency_y_stage0 <= in_frequency_area ? frequency_y : 12'd0;
            frequency_bounds_stage0 <= in_frequency_area;
            frequency_stage0 <= frequency;
            frequency_length_stage0 <= frequency_length;
            frequency_font_scale_16_stage0 <= font_scale == 5'd16;
            frequency_data_stage1 <= frequency_stage0;
            frequency_units_stage1 <= frequency_font_scale_16_stage0
                                          ? frequency_x_stage0[9:3]
                                          : frequency_x_stage0[8:2];
            frequency_row_units_stage1 <= frequency_font_scale_16_stage0
                                             ? frequency_y_stage0[5:3]
                                             : frequency_y_stage0[4:2];
            frequency_bounds_stage1 <= frequency_bounds_stage0;
            frequency_length_stage1 <= frequency_length_stage0;
            frequency_length_stage2 <= frequency_length_stage1;
            frequency_data_stage2 <= frequency_data_stage1;
            frequency_index_stage1 <= frequency_index_from_units;
            frequency_row_stage1 <= frequency_row_units_stage1;
            frequency_column_stage1 <= frequency_column_from_units;
            frequency_valid_stage1 <= frequency_valid_from_units;
            frequency_character_stage <= frequency_index_stage1 < 16
                ? frequency_data_stage2[127 - (frequency_index_stage1 * 8) -: 8]
                : 8'h20;
            frequency_row_stage <= frequency_row_stage1;
            frequency_column_stage <= frequency_column_stage1;
            frequency_valid_stage <= frequency_valid_stage1 &&
                                     frequency_index_stage1 < frequency_length_stage2 &&
                                     frequency_column_stage1 < 5;
        end
    end
endmodule

`default_nettype wire
