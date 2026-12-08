`timescale 1ns/1ps
module logo_full_equivalence_sim;
    `include "logo_size.vh"
    reg clk = 0, reset = 1;
    reg [11:0] x = 0, y = 0, y_next = 0;
    reg line_start = 0, line_end = 0, corner = 0;
    reg [11:0] size = 600;
    wire on_a, on_b;
    wire [23:0] rgb_a, rgb_b;
    reg [15:0] words [0:LOGO_ROM_WORDS-1];
    reg [15:0] reference_rom_data;
    reg [5:0] golden [0:382499];
    integer row, p, k, address, finish_address, length, offset;
    integer image, line, x_pos, writes;

    always #5 clk = ~clk;
    logo_renderer dut (
        .clk(clk), .reset(reset), .x_next(x), .line_start(line_start),
        .line_end(line_end), .y(y), .y_next(y_next), .v_active(12'd720),
        .logo_corner(corner), .logo_left(12'd100), .logo_top(12'd0),
        .logo_size(size), .logo_on(on_a), .logo_rgb(rgb_a)
    );
    logo_renderer reference (
        .clk(clk), .reset(reset), .x_next(x), .line_start(line_start),
        .line_end(line_end), .y(y), .y_next(y_next), .v_active(12'd720),
        .logo_corner(corner), .logo_left(12'd100), .logo_top(12'd0),
        .logo_size(size), .logo_on(on_b), .logo_rgb(rgb_b)
    );
    // The reference replaces only the ROM with the original unconditional read.
    always @(posedge clk)
        reference_rom_data <= words[reference.rom_address];

    initial begin
        $readmemh("logo.mem", words);
        force reference.rom_data = reference_rom_data;
        for (row = 0; row < 750; row = row + 1) begin
            address = words[row];
            finish_address = row == 749 ? LOGO_ROM_WORDS : words[row + 1];
            p = 0;
            offset = row < 600 ? row * 600 : 360000 + (row - 600) * 150;
            while (address < finish_address) begin
                length = words[address] >> 6;
                for (k = 0; k < length; k = k + 1) begin
                    if (p >= (row < 600 ? 600 : 150))
                        $fatal(1, "Source row %0d is too long", row);
                    golden[offset + p] = words[address][5:0];
                    p = p + 1;
                end
                address = address + 1;
            end
            if (p != (row < 600 ? 600 : 150))
                $fatal(1, "Invalid source row %0d length %0d", row, p);
        end

        for (image = 0; image < 2; image = image + 1) begin
            @(negedge clk);
            reset = 1;
            corner = image;
            size = image ? 150 : 600;
            repeat (3) @(negedge clk);
            reset = 0;
            for (line = 0; line <= size; line = line + 1) begin
                writes = 0;
                for (x_pos = 0; x_pos < 1650; x_pos = x_pos + 1) begin
                    @(negedge clk);
                    x = x_pos;
                    y = line == 0 ? 719 : line - 1;
                    y_next = line;
                    line_start = x_pos == 0;
                    line_end = x_pos == 1649;
                    if (dut.decoder_state !== reference.decoder_state ||
                        dut.rom_address !== reference.rom_address ||
                        dut.display_bank !== reference.display_bank ||
                        dut.write_bank !== reference.write_bank)
                        $fatal(1, "State mismatch image=%0d line=%0d x=%0d", image, line, x_pos);
                    if (dut.decoder_state == 5) begin
                        if (dut.write_bank == dut.display_bank || dut.write_x !== writes)
                            $fatal(1, "Invalid write bank/index image=%0d line=%0d", image, line);
                        offset = image ? 360000 + y_next * 150 : y_next * 600;
                        if (y_next >= size || dut.run_color !== golden[offset + writes])
                            $fatal(1, "Pixel mismatch image=%0d row=%0d col=%0d", image, y_next, writes);
                        writes = writes + 1;
                    end
                    @(posedge clk);
                    #1;
                    if (on_a !== on_b || rgb_a !== rgb_b ||
                        dut.line_valid0 !== reference.line_valid0 ||
                        dut.line_valid1 !== reference.line_valid1)
                        $fatal(1, "Output mismatch image=%0d line=%0d x=%0d", image, line, x_pos);
                end
                if (line < size && writes != size)
                    $fatal(1, "Decode deadline missed image=%0d row=%0d writes=%0d",
                           image, line, writes);
                if (line == size && writes != 0)
                    $fatal(1, "Unexpected write after final row");
            end
        end
        $display("PASS: all 382500 logo pixels, 750 row deadlines, bank ownership and cycle outputs");
        $finish;
    end
endmodule
