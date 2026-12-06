`default_nettype none

// 2048-byte spectrum ping-pong buffer. Data uses one 1024-byte bank per frame.
// Writes are in the UART clock domain; reads are in the pixel clock domain.
module spectrum_buffer #(
    parameter integer DATA_BITS = 11
) (
    input wire write_clk,
    input wire write_en,
    input wire [0:0] write_bank,
    input wire [DATA_BITS-1:0] write_addr,
    input wire [7:0] write_data,
    input wire read_clk,
    input wire [0:0] read_bank,
    input wire [DATA_BITS-1:0] read_addr,
    output reg [7:0] read_data = 0
);
    reg [7:0] memory [0:2047];

    always @(posedge write_clk) begin
        if (write_en)
            memory[{write_bank, write_addr[9:0]}] <= write_data;
    end

    always @(posedge read_clk)
        read_data <= memory[{read_bank, read_addr[9:0]}];
endmodule

`default_nettype wire
