`timescale 1ns/1ps
`default_nettype none

module waterfall_buffers_sim;
    reg write_clk = 0, read_clk = 0, we = 0, bank = 0, read_bank = 0;
    reg [8:0] word_address = 0;
    reg [31:0] word_data = 0;
    reg [10:0] byte_address = 0;
    wire [7:0] byte_data;
    integer i, b;
    function [7:0] sample;
        input integer selected_bank, column;
        begin
            sample = (column * 37 + (column >> 2) * 13 +
                      (column >> 5) * 17 + selected_bank * 19) & 255;
        end
    endfunction
    always #5 write_clk = ~write_clk;
    always #7 read_clk = ~read_clk;
    waterfall_line_buffer dut (
        .write_clk(write_clk), .write_enable(we), .write_bank(bank),
        .write_address(word_address), .write_data(word_data),
        .read_clk(read_clk), .read_bank(read_bank),
        .read_address(byte_address), .read_data(byte_data)
    );
    initial begin
        for (b = 0; b < 2; b = b + 1)
            for (i = 0; i < 288; i = i + 1) begin
                @(negedge write_clk);
                we = 1; bank = b; word_address = i;
                word_data = {sample(b, i*4+3), sample(b, i*4+2),
                             sample(b, i*4+1), sample(b, i*4)};
            end
        @(negedge write_clk); we = 0;
        for (b = 0; b < 2; b = b + 1)
            for (i = 0; i < 1152; i = i + 1) begin
                @(negedge read_clk); read_bank = b; byte_address = i;
                @(posedge read_clk); #1;
                if (byte_data !== sample(b, i))
                    $fatal(1, "Bank %0d byte %0d mismatch: %h", b, i, byte_data);
            end
        for (i = 0; i < 128; i = i + 1) begin
            @(negedge read_clk);
            read_bank = i[0];
            byte_address = (i * 97) % 1152;
            @(posedge read_clk); #1;
            if (byte_data !== sample(read_bank, byte_address))
                $fatal(1, "Random bank/address mismatch bank=%0d column=%0d",
                       read_bank, byte_address);
        end
        $display("PASS: dual-clock full-width line buffers and byte lanes");
        $finish;
    end
endmodule

`default_nettype wire
