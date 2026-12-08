`default_nettype none

// Logo renderer: RLE-compressed logo ROM, per-scanline decoder with double
// line buffering, and the pixel sampling pipeline. The decompression and
// double-buffering scheme is carried over unchanged; only the geometry now
// comes registered from the layout engine and the horizontal position is
// tracked with a counter instead of a per-pixel subtraction.
//
// Output alignment: logo_on is a stage-10 signal and logo_rgb is the
// combinational palette lookup consumed by the stage-11 output mux.
module logo_renderer(
    input wire clk,
    input wire reset,
    input wire [11:0] x_next,
    input wire line_start,
    input wire line_end,
    input wire [11:0] y,
    input wire [11:0] y_next,
    input wire [11:0] v_active,
    // Registered geometry from the layout engine
    input wire logo_corner,
    input wire [11:0] logo_left,
    input wire [11:0] logo_top,
    input wire [11:0] logo_size,
    output reg logo_on = 0,
    output wire [23:0] logo_rgb
);
    `include "logo_size.vh"
    (* ram_style = "block" *) reg [5:0] line_pixels [0:2047];
    reg [23:0] palette [0:63];

    initial begin
        $readmemh("palette.mem", palette);
    end

    // Decode the following scanline while the current scanline is displayed.
    // Row pointers occupy words 0..749; runs are {length[9:0], index[5:0]}.
    localparam [2:0] DEC_IDLE = 0, DEC_POINTER_WAIT = 1,
                     DEC_POINTER = 2, DEC_RUN_WAIT = 3,
                     DEC_RUN = 4, DEC_WRITE = 5;
    reg [2:0] decoder_state = DEC_IDLE;
    reg [15:0] rom_address = 0;
    wire [15:0] rom_data;

    generate
        if (LOGO_ROM_WORDS <= 36864) begin : compact_rom
            (* ram_style = "block" *) reg [15:0] main_rom [0:32767];
            (* ram_style = "block" *) reg [3:0] tail0 [0:4095];
            (* ram_style = "block" *) reg [3:0] tail1 [0:4095];
            (* ram_style = "block" *) reg [3:0] tail2 [0:4095];
            (* ram_style = "block" *) reg [3:0] tail3 [0:4095];
            reg [15:0] main_data;
            reg [3:0] tail0_data, tail1_data, tail2_data, tail3_data;
            reg bank_data;

            initial begin
                $readmemh("build/logo_main.mem", main_rom);
                $readmemh("build/logo_tail0.mem", tail0);
                $readmemh("build/logo_tail1.mem", tail1);
                $readmemh("build/logo_tail2.mem", tail2);
                $readmemh("build/logo_tail3.mem", tail3);
            end

            always @(posedge clk) begin
                bank_data <= rom_address[15];
                if (!rom_address[15])
                    main_data <= main_rom[rom_address[14:0]];
                if (rom_address[15]) begin
                    tail0_data <= tail0[rom_address[11:0]];
                    tail1_data <= tail1[rom_address[11:0]];
                    tail2_data <= tail2[rom_address[11:0]];
                    tail3_data <= tail3[rom_address[11:0]];
                end
            end
            assign rom_data = bank_data
                ? {tail3_data, tail2_data, tail1_data, tail0_data} : main_data;
        end else begin : full_rom
            (* ram_style = "block" *) reg [15:0] memory [0:LOGO_ROM_WORDS-1];
            reg [15:0] data;
            initial $readmemh("logo.mem", memory);
            always @(posedge clk)
                data <= memory[rom_address];
            assign rom_data = data;
        end
    endgenerate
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
    wire next_logo_row = y_next >= logo_top &&
                         y_next < logo_top + logo_size &&
                         y_next < v_active;
    wire line_valid = display_bank
        ? line_valid1 && line_y1 == y && line_corner1 == logo_corner
        : line_valid0 && line_y0 == y && line_corner0 == logo_corner;

    always @(posedge clk) begin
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
            if (line_end)
                display_bank <= ~display_bank;
            if (line_start) begin
                // Invalidate before writing, so an incomplete row is never shown.
                if (display_bank)
                    line_valid0 <= 0;
                else
                    line_valid1 <= 0;
                decoder_state <= DEC_IDLE;
                if (next_logo_row) begin
                    rom_address <= (logo_corner ? 16'd600 : 16'd0) +
                                   (y_next - logo_top);
                    decode_y <= y_next;
                    decode_corner <= logo_corner;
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

    // Per-line vertical decode and horizontal scan counter (stage 0).
    reg logo_row = 0;
    reg [9:0] logo_x = 0;
    reg running = 0;

    always @(posedge clk) begin
        if (reset) begin
            logo_row <= 0;
            logo_x <= 0;
            running <= 0;
        end else begin
            if (line_start)
                logo_row <= y >= logo_top && y < logo_top + logo_size &&
                            y < v_active;
            if (x_next == logo_left) begin
                logo_x <= 0;
                running <= 1;
            end else if (running) begin
                if (logo_x == logo_size[9:0] - 1'b1)
                    running <= 0;
                else
                    logo_x <= logo_x + 1'b1;
            end
        end
    end

    wire in_logo = running && logo_row;

    // Sampling pipeline: stage 1 through the registered BRAM read at stage 6,
    // then a fixed delay to the stage-10 output.
    reg [9:0] logo_x_s1 = 0, logo_x_s2 = 0, logo_x_s3 = 0;
    reg bank_s1 = 0, bank_s2 = 0, bank_s3 = 0;
    reg [10:0] address_calc = 0;
    reg [10:0] address = 0;
    reg active_s1 = 0, active_s2 = 0, active_s3 = 0, active_s4 = 0;
    reg active_s5 = 0, active_s6 = 0, active_s7 = 0, active_s8 = 0;
    reg active_s9 = 0;
    reg [5:0] pixel = 0;
    reg [5:0] pixel_s7 = 0, pixel_s8 = 0, pixel_s9 = 0, pixel_s10 = 0;

    always @(posedge clk) begin
        if (reset) begin
            logo_x_s1 <= 0; logo_x_s2 <= 0; logo_x_s3 <= 0;
            bank_s1 <= 0; bank_s2 <= 0; bank_s3 <= 0;
            address_calc <= 0;
            address <= 0;
            active_s1 <= 0; active_s2 <= 0; active_s3 <= 0; active_s4 <= 0;
            active_s5 <= 0; active_s6 <= 0; active_s7 <= 0; active_s8 <= 0;
            active_s9 <= 0;
            logo_on <= 0;
            pixel_s7 <= 0; pixel_s8 <= 0; pixel_s9 <= 0; pixel_s10 <= 0;
        end else begin
            active_s1 <= in_logo && line_valid;
            logo_x_s1 <= in_logo ? logo_x : 10'd0;
            bank_s1 <= display_bank;
            logo_x_s2 <= logo_x_s1;
            bank_s2 <= bank_s1;
            active_s2 <= active_s1;
            logo_x_s3 <= logo_x_s2;
            bank_s3 <= bank_s2;
            active_s3 <= active_s2;
            address_calc <= {bank_s3, logo_x_s3};
            active_s4 <= active_s3;
            address <= address_calc;
            active_s5 <= active_s4;
            // Address and enable both describe stage 5; the RAM result is stage 6.
            if (active_s5)
                pixel <= line_pixels[address];
            active_s6 <= active_s5;
            pixel_s7 <= pixel;
            pixel_s8 <= pixel_s7;
            pixel_s9 <= pixel_s8;
            pixel_s10 <= pixel_s9;
            active_s7 <= active_s6;
            active_s8 <= active_s7;
            active_s9 <= active_s8;
            logo_on <= active_s9;
        end
    end

    assign logo_rgb = palette[pixel_s10];
endmodule

`default_nettype wire
