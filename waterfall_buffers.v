`default_nettype none

module waterfall_staging_buffer (
    input wire write_clk, input wire write_enable,
    input wire [10:0] write_address, input wire [7:0] write_data,
    input wire read_clk, input wire [10:0] read_address,
    output reg [7:0] read_data = 0
);
    reg [7:0] memory [0:2047];
    always @(posedge write_clk)
        if (write_enable)
            memory[write_address] <= write_data;
    always @(posedge read_clk)
        read_data <= memory[read_address];
endmodule

module waterfall_line_buffer (
    input wire write_clk, input wire write_enable, input wire write_bank,
    input wire [8:0] write_address, input wire [31:0] write_data,
    input wire read_clk, input wire read_bank, input wire [10:0] read_address,
    output wire [7:0] read_data
);
    wire [31:0] word;
    reg [1:0] lane = 0;
    genvar half;
    generate for (half = 0; half < 2; half = half + 1) begin: halves
        wire [31:0] read_half;
        SDPB #(.READ_MODE(1'b0), .BIT_WIDTH_0(16), .BIT_WIDTH_1(16)) memory (
            .DO(read_half), .DI({16'b0, write_data[half*16 +: 16]}),
            .BLKSELA(3'b000), .BLKSELB(3'b000),
            .ADA({write_bank, write_address, 4'b0011}),
            .ADB({read_bank, read_address[10:2], 4'b0000}),
            .CLKA(write_clk), .CLKB(read_clk), .CEA(write_enable),
            .CEB(1'b1), .OCE(1'b1), .RESETA(1'b0), .RESETB(1'b0)
        );
        assign word[half*16 +: 16] = read_half[15:0];
    end endgenerate
    always @(posedge read_clk)
        lane <= read_address[1:0];
    assign read_data = lane == 0 ? word[7:0] :
                       lane == 1 ? word[15:8] :
                       lane == 2 ? word[23:16] : word[31:24];
endmodule

`default_nettype wire
