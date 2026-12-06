`default_nettype none

module uart_rx #(
    parameter integer CLK_HZ = 27000000,
    parameter integer BAUD = 115200
) (
    input wire clk,
    input wire rx,
    output reg [7:0] data = 8'd0,
    output reg data_valid = 1'b0
);
    localparam integer BIT_TICKS = CLK_HZ / BAUD;
    localparam integer HALF_BIT_TICKS = BIT_TICKS / 2;
    // Account for the two-flop RX synchronizer before timing the start midpoint.
    localparam integer START_DELAY_TICKS =
        (HALF_BIT_TICKS > 2) ? HALF_BIT_TICKS - 2 : 1;
    localparam [2:0] IDLE = 3'd0, START = 3'd1, DATA = 3'd2,
                     STOP = 3'd3, RECOVER = 3'd4;

    reg rx_meta = 1'b1;
    reg rx_sync = 1'b1;
    reg [2:0] state = IDLE;
    reg [31:0] tick_count = 0;
    reg [2:0] bit_index = 0;
    reg [7:0] shift = 0;

    always @(posedge clk) begin
        rx_meta <= rx;
        rx_sync <= rx_meta;
        data_valid <= 1'b0;

        case (state)
            IDLE: begin
                if (!rx_sync) begin
                    tick_count <= START_DELAY_TICKS - 1;
                    state <= START;
                end
            end
            START: begin
                if (tick_count != 0) begin
                    tick_count <= tick_count - 1'b1;
                end else if (!rx_sync) begin
                    tick_count <= BIT_TICKS - 1;
                    bit_index <= 0;
                    state <= DATA;
                end else begin
                    state <= IDLE;
                end
            end
            DATA: begin
                if (tick_count != 0) begin
                    tick_count <= tick_count - 1'b1;
                end else begin
                    shift[bit_index] <= rx_sync;
                    tick_count <= BIT_TICKS - 1;
                    if (bit_index == 3'd7)
                        state <= STOP;
                    else
                        bit_index <= bit_index + 1'b1;
                end
            end
            STOP: begin
                if (tick_count != 0) begin
                    tick_count <= tick_count - 1'b1;
                end else begin
                    if (rx_sync) begin
                        data <= shift;
                        data_valid <= 1'b1;
                        state <= IDLE;
                    end else begin
                        state <= RECOVER;
                    end
                end
            end
            RECOVER: begin
                if (rx_sync)
                    state <= IDLE;
            end
            default: state <= IDLE;
        endcase
    end
endmodule

`default_nettype wire
