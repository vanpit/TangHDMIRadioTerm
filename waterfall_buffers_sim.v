`timescale 1ns/1ps
`default_nettype none

module waterfall_buffers_sim;
    reg write_clk = 0, read_clk = 0, we = 0, bank = 0, read_bank = 0;
    reg [8:0] word_address = 0;
    reg [31:0] word_data = 0;
    reg [10:0] byte_address = 0;
    wire [7:0] byte_data;
    integer i, b;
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
                word_data = {8'(b + i + 3), 8'(b + i + 2),
                             8'(b + i + 1), 8'(b + i)};
            end
        @(negedge write_clk); we = 0;
        for (b = 0; b < 2; b = b + 1)
            for (i = 0; i < 1152; i = i + 1) begin
                @(negedge read_clk); read_bank = b; byte_address = i;
                @(posedge read_clk); #1;
                if (byte_data !== 8'(b + i / 4 + i % 4))
                    $fatal(1, "Bank %0d byte %0d mismatch: %h", b, i, byte_data);
            end
        $display("PASS: dual-clock full-width line buffers and byte lanes");
        $finish;
    end
endmodule

`default_nettype wire
