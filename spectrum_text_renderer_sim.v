`timescale 1ns/1ps
`default_nettype none

module spectrum_text_renderer_sim;
    reg clk = 0;
    reg reset = 1;
    reg [11:0] x = 0;
    reg [11:0] x_next = 0;
    reg line_start = 0;
    reg [11:0] y = 0;
    reg [4:0] width_length = 0;
    reg [4:0] shift_length = 0;
    reg [4:0] notch_length = 0;
    reg [4:0] contour_length = 0;
    reg [127:0] width_text = {16{8'h20}};
    reg [127:0] shift_text = {16{8'h20}};
    reg [127:0] notch_text = {16{8'h20}};
    reg [127:0] contour_text = {16{8'h20}};
    reg [7:0] text_char = 8'h20;
    wire [5:0] text_address;
    wire pixel_on;
    wire value_pixel_on;
    wire [12:0] reference_on;
    wire [3:0] reference_value_on;
    reg [1:0] status = 0;
    reg [127:0] status_text = 0;
    wire status_on, status_reference_on;
    reg [4:0] rf_length0 = 0, rf_length1 = 0, rf_length2 = 0;
    reg [127:0] rf_text0 = "1234567890ABCDEF";
    reg [127:0] rf_text1 = "FREQ 7.123456MHz";
    reg [127:0] rf_text2 = "9876543210ZYXWVU";
    reg [7:0] rf_char = 8'h20;
    wire [5:0] rf_address;
    wire rf_pixel_on;
    wire [2:0] rf_reference_on;
    integer length_index;
    integer row_index;

    always #5 clk = ~clk;
    always @(posedge clk) begin
        case (text_address[5:4])
            2'd0: text_char <= width_text[127 - (text_address[3:0] * 8) -: 8];
            2'd1: text_char <= shift_text[127 - (text_address[3:0] * 8) -: 8];
            2'd2: text_char <= notch_text[127 - (text_address[3:0] * 8) -: 8];
            2'd3: text_char <= contour_text[127 - (text_address[3:0] * 8) -: 8];
            default: text_char <= 8'h20;
        endcase
        case (rf_address[5:4])
            2'd0: rf_char <= rf_text0[127 - (rf_address[3:0] * 8) -: 8];
            2'd1: rf_char <= rf_text1[127 - (rf_address[3:0] * 8) -: 8];
            default: rf_char <= rf_text2[127 - (rf_address[3:0] * 8) -: 8];
        endcase
    end

    spectrum_text_renderer dut (
        .clk(clk), .reset(reset),
        .x(x), .line_start(line_start), .y(y),
        .scale_top(12'd656), .filter_top(12'd684),
        .scale_x0(12'd64), .scale_x1(12'd352), .scale_x2(12'd640),
        .scale_x3(12'd928), .scale_x4(12'd1204),
        .width_label_x(12'd64), .width_value_x(12'd132),
        .shift_label_x(12'd352), .shift_value_x(12'd420),
        .notch_label_x(12'd640), .notch_value_x(12'd708),
        .contour_label_x(12'd928), .contour_value_x(12'd1020),
        .width_length(width_length), .shift_length(shift_length),
        .notch_length(notch_length), .contour_length(contour_length),
        .text_char(text_char), .text_address(text_address),
        .pixel_on(pixel_on), .value_pixel_on(value_pixel_on)
    );

    spectrum_text_renderer #(.SDRAM_STATUS_ENABLE(1)) status_dut (
        .clk(clk), .reset(reset), .x(x), .line_start(line_start), .y(y),
        .scale_top(12'd656), .filter_top(12'd684),
        .status_left(12'd16), .status_top(12'd4), .status(status),
        .scale_x0(12'd64), .scale_x1(12'd352), .scale_x2(12'd640),
        .scale_x3(12'd928), .scale_x4(12'd1204),
        .width_label_x(12'd64), .width_value_x(12'd132),
        .shift_label_x(12'd352), .shift_value_x(12'd420),
        .notch_label_x(12'd640), .notch_value_x(12'd708),
        .contour_label_x(12'd928), .contour_value_x(12'd1020),
        .width_length(5'd0), .shift_length(5'd0), .notch_length(5'd0),
        .contour_length(5'd0), .text_char(8'h20), .text_address(),
        .pixel_on(), .value_pixel_on(), .status_pixel_on(status_on)
    );
    spectrum_text_renderer #(.RF_ENABLE(1)) rf_dut (
        .clk(clk), .reset(reset), .x(x), .line_start(line_start), .y(y),
        .scale_top(12'd656), .filter_top(12'd684),
        .rf_mode(1'b1),
        .rf_x0(12'd64), .rf_x1(12'd352), .rf_x2(12'd640),
        .rf_length0(rf_length0), .rf_length1(rf_length1),
        .rf_length2(rf_length2), .rf_char(rf_char), .rf_address(rf_address),
        .text_char(8'h20), .text_address(),
        .pixel_on(rf_pixel_on), .value_pixel_on(), .status_pixel_on()
    );
    text_renderer_reference #(.UNIT_SHIFT_HI(2), .UNIT_SHIFT_LO(1), .FREQ_GLYPHS(1))
    ref_rf0 (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(12'd64), .top(12'd656), .height(12'd14),
        .length(rf_length0), .text(rf_text0), .colors({16{8'hff}}),
        .pixel_on(rf_reference_on[0]), .color()
    );
    text_renderer_reference #(.UNIT_SHIFT_HI(2), .UNIT_SHIFT_LO(1), .FREQ_GLYPHS(1))
    ref_rf1 (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(12'd352), .top(12'd656), .height(12'd14),
        .length(rf_length1), .text(rf_text1), .colors({16{8'hff}}),
        .pixel_on(rf_reference_on[1]), .color()
    );
    text_renderer_reference #(.UNIT_SHIFT_HI(2), .UNIT_SHIFT_LO(1), .FREQ_GLYPHS(1))
    ref_rf2 (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(12'd640), .top(12'd656), .height(12'd14),
        .length(rf_length2), .text(rf_text2), .colors({16{8'hff}}),
        .pixel_on(rf_reference_on[2]), .color()
    );
    text_renderer_reference #(.UNIT_SHIFT_HI(2), .UNIT_SHIFT_LO(1), .FREQ_GLYPHS(1))
    ref_status (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(12'd16), .top(12'd4), .height(12'd14),
        .length(5'd10), .text(status_text), .colors({16{8'hff}}),
        .pixel_on(status_reference_on), .color()
    );

    text_renderer_reference #(.UNIT_SHIFT_HI(2), .UNIT_SHIFT_LO(1), .FREQ_GLYPHS(1))
    ref_width_name (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(12'd64), .top(12'd684), .height(12'd14),
        .length(5'd5), .text(128'h57494454480000000000000000000000),
        .colors({16{8'hff}}), .pixel_on(reference_on[0]), .color()
    );
    text_renderer_reference #(.UNIT_SHIFT_HI(2), .UNIT_SHIFT_LO(1), .FREQ_GLYPHS(1))
    ref_width_value (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(12'd132), .top(12'd684), .height(12'd14),
        .length(width_length), .text(width_text),
        .colors({16{8'hff}}), .pixel_on(reference_on[1]), .color()
    );
    text_renderer_reference #(.UNIT_SHIFT_HI(2), .UNIT_SHIFT_LO(1), .FREQ_GLYPHS(1))
    ref_shift_name (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(12'd352), .top(12'd684), .height(12'd14),
        .length(5'd5), .text(128'h53484946540000000000000000000000),
        .colors({16{8'hff}}), .pixel_on(reference_on[2]), .color()
    );
    text_renderer_reference #(.UNIT_SHIFT_HI(2), .UNIT_SHIFT_LO(1), .FREQ_GLYPHS(1))
    ref_shift_value (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(12'd420), .top(12'd684), .height(12'd14),
        .length(shift_length), .text(shift_text),
        .colors({16{8'hff}}), .pixel_on(reference_on[3]), .color()
    );
    text_renderer_reference #(.UNIT_SHIFT_HI(2), .UNIT_SHIFT_LO(1), .FREQ_GLYPHS(1))
    ref_notch_name (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(12'd640), .top(12'd684), .height(12'd14),
        .length(5'd5), .text(128'h4E4F5443480000000000000000000000),
        .colors({16{8'hff}}), .pixel_on(reference_on[4]), .color()
    );
    text_renderer_reference #(.UNIT_SHIFT_HI(2), .UNIT_SHIFT_LO(1), .FREQ_GLYPHS(1))
    ref_notch_value (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(12'd708), .top(12'd684), .height(12'd14),
        .length(notch_length), .text(notch_text),
        .colors({16{8'hff}}), .pixel_on(reference_on[5]), .color()
    );
    text_renderer_reference #(.UNIT_SHIFT_HI(2), .UNIT_SHIFT_LO(1), .FREQ_GLYPHS(1))
    ref_contour_name (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(12'd928), .top(12'd684), .height(12'd14),
        .length(5'd7), .text(128'h434F4E544F5552000000000000000000),
        .colors({16{8'hff}}), .pixel_on(reference_on[6]), .color()
    );
    text_renderer_reference #(.UNIT_SHIFT_HI(2), .UNIT_SHIFT_LO(1), .FREQ_GLYPHS(1))
    ref_contour_value (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(12'd1020), .top(12'd684), .height(12'd14),
        .length(contour_length), .text(contour_text),
        .colors({16{8'hff}}), .pixel_on(reference_on[7]), .color()
    );
    text_renderer_reference #(.UNIT_SHIFT_HI(2), .UNIT_SHIFT_LO(1), .FREQ_GLYPHS(1))
    ref_scale0 (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(12'd64), .top(12'd656), .height(12'd14),
        .length(5'd15), .text(128'h302020202020202020202020302E3520),
        .colors({16{8'hff}}), .pixel_on(reference_on[8]), .color()
    );
    text_renderer_reference #(.UNIT_SHIFT_HI(2), .UNIT_SHIFT_LO(1), .FREQ_GLYPHS(1))
    ref_scale1 (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(12'd352), .top(12'd656), .height(12'd14),
        .length(5'd15), .text(128'h312020202020202020202020312E3520),
        .colors({16{8'hff}}), .pixel_on(reference_on[9]), .color()
    );
    text_renderer_reference #(.UNIT_SHIFT_HI(2), .UNIT_SHIFT_LO(1), .FREQ_GLYPHS(1))
    ref_scale2 (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(12'd640), .top(12'd656), .height(12'd14),
        .length(5'd15), .text(128'h322020202020202020202020322E3520),
        .colors({16{8'hff}}), .pixel_on(reference_on[10]), .color()
    );
    text_renderer_reference #(.UNIT_SHIFT_HI(2), .UNIT_SHIFT_LO(1), .FREQ_GLYPHS(1))
    ref_scale3 (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(12'd928), .top(12'd656), .height(12'd14),
        .length(5'd15), .text(128'h332020202020202020202020332E3520),
        .colors({16{8'hff}}), .pixel_on(reference_on[11]), .color()
    );
    text_renderer_reference #(.UNIT_SHIFT_HI(2), .UNIT_SHIFT_LO(1), .FREQ_GLYPHS(1))
    ref_scale4 (
        .clk(clk), .reset(reset), .x_next(x_next), .line_start(line_start), .y(y),
        .scale16(1'b0), .left(12'd1204), .top(12'd656), .height(12'd14),
        .length(5'd1), .text(128'h34202020202020202020202020202020),
        .colors({16{8'hff}}), .pixel_on(reference_on[12]), .color()
    );

    assign reference_value_on = {
        reference_on[7], reference_on[5], reference_on[3], reference_on[1]
    };

    task scan_line;
        input [11:0] scan_y;
        integer pixel;
        begin
            @(negedge clk);
            y = scan_y;
            x = 0;
            x_next = 1;
            line_start = 1;
            for (pixel = 0; pixel < 1280; pixel = pixel + 1) begin
                @(posedge clk);
                #1;
                if (pixel_on !== (|reference_on))
                    $fatal(1, "Spectrum text mismatch at (%0d,%0d): got %b expected %b",
                           pixel, scan_y, pixel_on, |reference_on);
                if (value_pixel_on !== (|reference_value_on))
                    $fatal(1, "Value classification mismatch at (%0d,%0d)",
                           pixel, scan_y);
                if (status_on !== status_reference_on)
                    $fatal(1, "SDRAM status mismatch at (%0d,%0d), state %0d",
                           pixel, scan_y, status);
                if (rf_pixel_on !== (|rf_reference_on))
                    $fatal(1, "RF text mismatch at (%0d,%0d), lengths %0d/%0d/%0d",
                           pixel, scan_y, rf_length0, rf_length1, rf_length2);
                @(negedge clk);
                line_start = 0;
                x = pixel + 1;
                x_next = pixel + 2;
            end
        end
    endtask

    initial begin
        repeat (3) @(posedge clk);
        @(negedge clk);
        reset = 0;
        width_text = 128'h332E30206B487A202020202020202020;
        shift_text = 128'h2B32303020487A202020202020202020;
        notch_text = 128'h2D32303020487A202020202020202020;
        contour_text = 128'h534F4654202020202020202020202020;
        status_text = "SDRAM INIT      ";

        for (length_index = 0; length_index <= 16; length_index = length_index + 1) begin
            width_length = length_index;
            shift_length = length_index;
            notch_length = length_index;
            contour_length = length_index;
            rf_length0 = length_index;
            rf_length1 = length_index;
            rf_length2 = length_index;
            scan_line(12'd656 + (length_index % 14));
            scan_line(12'd684 + ((length_index + 5) % 14));
        end

        width_length = 7;
        shift_length = 7;
        notch_length = 7;
        contour_length = 4;
        for (row_index = 0; row_index < 14; row_index = row_index + 1) begin
            scan_line(12'd656 + row_index);
            scan_line(12'd684 + row_index);
        end

        width_text = 128'h3139353020487A202020202020202020;
        width_length = 7;
        shift_text = 128'h4F464620202020202020202020202020;
        shift_length = 3;
        notch_text = 128'h534F4654202020202020202020202020;
        notch_length = 4;
        contour_text = 128'h2B32303020487A202020202020202020;
        contour_length = 7;
        scan_line(12'd656);
        scan_line(12'd669);
        scan_line(12'd684);
        scan_line(12'd697);

        for (length_index = 0; length_index < 4; length_index = length_index + 1) begin
            status = length_index;
            case (length_index)
                0: status_text = "SDRAM INIT      ";
                1: status_text = "SDRAM TEST      ";
                2: status_text = "SDRAM OK        ";
                3: status_text = "SDRAM ERR       ";
            endcase
            for (row_index = 3; row_index <= 18; row_index = row_index + 1)
                scan_line(row_index);
        end
        $display("PASS: RF, audio spectrum and SDRAM status text match reference renderers");
        $finish;
    end
endmodule

module text_renderer_reference #(
    parameter UNIT_SHIFT_HI = 4,
    parameter UNIT_SHIFT_LO = 3,
    parameter FREQ_GLYPHS = 0
)(
    input wire clk,
    input wire reset,
    input wire [11:0] x_next,
    input wire line_start,
    input wire [11:0] y,
    input wire scale16,
    input wire [11:0] left,
    input wire [11:0] top,
    input wire [11:0] height,
    input wire [4:0] length,
    input wire [127:0] text,
    input wire [127:0] colors,
    output wire pixel_on,
    output wire [7:0] color
);
    wire [3:0] text_address;
    wire [7:0] text_char = text[127 - (text_address * 8) -: 8];
    wire [7:0] text_color = colors[127 - (text_address * 8) -: 8];

    text_renderer #(
        .UNIT_SHIFT_HI(UNIT_SHIFT_HI),
        .UNIT_SHIFT_LO(UNIT_SHIFT_LO),
        .FREQ_GLYPHS(FREQ_GLYPHS)
    ) renderer (
        .clk(clk),
        .reset(reset),
        .x_next(x_next),
        .line_start(line_start),
        .y(y),
        .scale16(scale16),
        .left(left),
        .top(top),
        .height(height),
        .length(length),
        .text_char(text_char),
        .text_color(text_color),
        .text_address(text_address),
        .pixel_on(pixel_on),
        .color(color)
    );
endmodule

`default_nettype wire
