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
    reg [31:0] memory [0:1023];
    reg [31:0] word = 0;
    reg [1:0] lane = 0;
    always @(posedge write_clk)
        if (write_enable)
            memory[{write_bank, write_address}] <= write_data;
    always @(posedge read_clk) begin
        word <= memory[{read_bank, read_address[10:2]}];
        lane <= read_address[1:0];
    end
    assign read_data = lane == 0 ? word[7:0] :
                       lane == 1 ? word[15:8] :
                       lane == 2 ? word[23:16] : word[31:24];
endmodule

`default_nettype wire
