`default_nettype none

module uart_tx #(
    parameter integer CLK_HZ = 27000000,
    parameter integer BAUD = 115200
) (
    input wire clk,
    input wire [7:0] data,
    input wire start,
    output reg tx = 1'b1,
    output reg busy = 1'b0
);
    localparam integer BIT_TICKS = CLK_HZ / BAUD;
    reg [31:0] tick_count = 0;
    reg [3:0] bit_index = 0;
    reg [7:0] shift = 0;

    always @(posedge clk) begin
        if (!busy) begin
            if (start) begin
                shift <= data;
                tx <= 1'b0;
                busy <= 1'b1;
                tick_count <= BIT_TICKS - 1;
                bit_index <= 0;
            end
        end else if (tick_count != 0) begin
            tick_count <= tick_count - 1'b1;
        end else begin
            tick_count <= BIT_TICKS - 1;
            if (bit_index < 8) begin
                tx <= shift[bit_index];
                bit_index <= bit_index + 1'b1;
            end else if (bit_index == 8) begin
                tx <= 1'b1;
                bit_index <= bit_index + 1'b1;
            end else begin
                busy <= 1'b0;
            end
        end
    end
endmodule

`default_nettype wire
