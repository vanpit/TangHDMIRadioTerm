`default_nettype none

module status_panel_line_renderer(
    input wire clk, input wire reset,
    input wire [11:0] x, input wire [11:0] h_active,
    input wire [11:0] next_y,
    input wire panel_visible, input wire [4:0] panel_count,
    input wire [11:0] clip_left, clip_top, clip_right, clip_bottom,
    output reg [3:0] order_address = 0,
    input wire [3:0] order_data,
    output reg [3:0] descriptor_address = 0,
    input wire [87:0] descriptor,
    output reg [7:0] text_address = 0,
    input wire [7:0] text_data,
    output reg pixel_on = 0,
    output reg [23:0] color = 0
);
    reg [4:0] line_count = 0, prepared_count = 0, scan_index = 0, draw_index = 0;
    reg [2:0] prep_state = 0;
    reg [11:0] prepared_y = 0;
    reg [3:0] prepared_slot = 0;

    reg next_valid = 0, load_next = 0;
    reg [11:0] next_x = 0;
    reg [2:0] next_row = 0;
    reg [7:0] next_scale = 1, next_char = 0;
    reg [4:0] next_length = 0;
    reg [23:0] next_color = 0;
    reg [3:0] next_slot = 0;

    reg running = 0;
    reg [7:0] current_char = 0, current_scale = 1;
    reg [2:0] current_row = 0, column = 0;
    reg [4:0] current_length = 0, char_index = 0;
    reg [3:0] current_slot = 0, phase = 0;
    reg [23:0] current_color = 0;
    reg [7:0] char_s1 = 0;
    reg [2:0] row_s1 = 0, column_s1 = 0;
    reg [23:0] color_s1 = 0;
    reg valid_s1 = 0;

    wire [11:0] object_x = {descriptor[19:16], descriptor[15:8]};
    wire [11:0] object_y = {descriptor[35:32], descriptor[31:24]};
    wire [7:0] object_scale = descriptor[47:40];
    wire [7:0] object_length = descriptor[87:80];
    wire [12:0] object_height = ({5'd0, object_scale} << 3) - {5'd0, object_scale};
    wire [12:0] object_y_offset = {1'b0, prepared_y} - {1'b0, object_y};
    wire object_on_line = descriptor[72] && object_length != 0 &&
        prepared_y >= clip_top && prepared_y < clip_bottom &&
        prepared_y >= object_y &&
        object_y_offset < object_height;
    wire starting = next_valid && x == next_x;

    function [2:0] row_for_scale;
        input [11:0] delta;
        input [7:0] scale;
        begin
            case (scale)
                1: row_for_scale = delta[2:0];
                2: row_for_scale = delta[3:1];
                3: begin
                    if (delta < 3) row_for_scale = 0;
                    else if (delta < 6) row_for_scale = 1;
                    else if (delta < 9) row_for_scale = 2;
                    else if (delta < 12) row_for_scale = 3;
                    else if (delta < 15) row_for_scale = 4;
                    else if (delta < 18) row_for_scale = 5;
                    else row_for_scale = 6;
                end
                4: row_for_scale = delta[4:2];
                6: begin
                    if (delta < 6) row_for_scale = 0;
                    else if (delta < 12) row_for_scale = 1;
                    else if (delta < 18) row_for_scale = 2;
                    else if (delta < 24) row_for_scale = 3;
                    else if (delta < 30) row_for_scale = 4;
                    else if (delta < 36) row_for_scale = 5;
                    else row_for_scale = 6;
                end
                8: row_for_scale = delta[5:3];
                default: row_for_scale = 0;
            endcase
        end
    endfunction

    wire [63:0] line_write_data = {
        object_x, row_for_scale(object_y_offset[11:0], object_scale),
        object_scale, object_length[4:0],
        descriptor[55:48], descriptor[63:56], descriptor[71:64],
        text_data, prepared_slot
    };
    wire [63:0] line_read_data;
    wire line_write_enable = !reset && x != h_active &&
                             prep_state == 4 && object_on_line;
    genvar nibble;
    generate
        for (nibble = 0; nibble < 16; nibble = nibble + 1) begin: line_memory
            RAM16SDP4 memory (
                .DO(line_read_data[nibble*4 +: 4]),
                .DI(line_write_data[nibble*4 +: 4]),
                .WAD(prepared_count[3:0]), .RAD(draw_index[3:0]),
                .WRE(line_write_enable), .CLK(clk)
            );
        end
    endgenerate

`include "status_panel_font.vh"

    always @(posedge clk) begin
        if (reset) begin
            order_address <= 0;
            descriptor_address <= 0;
            text_address <= 0;
            line_count <= 0;
            prepared_count <= 0;
            scan_index <= 0;
            draw_index <= 0;
            prep_state <= 0;
            next_valid <= 0;
            load_next <= 0;
            running <= 0;
            valid_s1 <= 0;
            pixel_on <= 0;
            color <= 0;
        end else begin
            pixel_on <= valid_s1 && glyph_pixel(char_s1, row_s1, column_s1);
            color <= color_s1;
            valid_s1 <= (starting || running) &&
                        x >= clip_left && x <= clip_right &&
                        (starting || column != 5);
            char_s1 <= starting ? next_char : current_char;
            row_s1 <= starting ? next_row : current_row;
            column_s1 <= starting ? 0 : column;
            color_s1 <= starting ? next_color : current_color;

            if (x == h_active) begin
                running <= 0;
                next_valid <= 0;
                load_next <= 0;
                prepared_count <= 0;
                scan_index <= 0;
                order_address <= 0;
                prepared_y <= next_y;
                if (panel_visible && panel_count != 0)
                    prep_state <= 1;
                else begin
                    prep_state <= 0;
                    line_count <= 0;
                end
            end else if (prep_state != 0) begin
                case (prep_state)
                    1: prep_state <= 2;
                    2: begin
                        descriptor_address <= order_data;
                        text_address <= {order_data, 4'd0};
                        prepared_slot <= order_data;
                        prep_state <= 3;
                    end
                    3: prep_state <= 4;
                    4: begin
                        if (object_on_line) begin
                            prepared_count <= prepared_count + 1'b1;
                        end
                        if (scan_index + 1'b1 == panel_count) begin
                            line_count <= prepared_count + object_on_line;
                            prep_state <= 5;
                        end else begin
                            scan_index <= scan_index + 1'b1;
                            order_address <= scan_index[3:0] + 4'd1;
                            prep_state <= 1;
                        end
                    end
                    5: begin
                        draw_index <= 0;
                        load_next <= 1;
                        prep_state <= 0;
                    end
                    default: prep_state <= 0;
                endcase
            end else begin
                if (load_next) begin
                    load_next <= 0;
                    if (draw_index < line_count) begin
                        {next_x, next_row, next_scale, next_length,
                         next_color, next_char, next_slot} <= line_read_data;
                        next_valid <= 1;
                    end else
                        next_valid <= 0;
                end
                if (starting) begin
                    next_valid <= 0;
                    draw_index <= draw_index + 1'b1;
                    load_next <= 1;
                    running <= 1;
                    current_char <= next_char;
                    current_row <= next_row;
                    current_scale <= next_scale;
                    current_length <= next_length;
                    current_color <= next_color;
                    current_slot <= next_slot;
                    char_index <= 0;
                    text_address <= {next_slot, 4'd1};
                    if (next_scale == 1) begin
                        column <= 1;
                        phase <= 0;
                    end else begin
                        column <= 0;
                        phase <= 1;
                    end
                end else if (running) begin
                    if (phase == current_scale - 1'b1) begin
                        phase <= 0;
                        if (column == 5) begin
                            column <= 0;
                            if (char_index + 1'b1 == current_length)
                                running <= 0;
                            else begin
                                char_index <= char_index + 1'b1;
                                current_char <= text_data;
                                text_address <= {current_slot, char_index[3:0] + 4'd2};
                            end
                        end else
                            column <= column + 1'b1;
                    end else
                        phase <= phase + 1'b1;
                end
            end
        end
    end
endmodule

`default_nettype wire
