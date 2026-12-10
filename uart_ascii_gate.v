`default_nettype none

// Prevent binary COBS contents and oversized A5 payloads from being parsed
// as independent callsign commands.
module uart_ascii_gate #(
    parameter integer CLK_HZ = 27000000
) (
    input wire clk, input wire [7:0] rx_data, input wire rx_valid,
    output wire ascii_valid
);
    localparam integer TIMEOUT = CLK_HZ / 10;
    localparam integer TIMEOUT_BITS = TIMEOUT > 1 ? $clog2(TIMEOUT + 1) : 1;
    reg binary_mode = 0, binary_has_data = 0, skip = 0;
    reg [2:0] state = 0;
    reg [7:0] remaining = 0, command = 0;
    reg [TIMEOUT_BITS-1:0] timeout_count = 0;
    assign ascii_valid = rx_valid && !binary_mode &&
        !(state == 0 && rx_data != 8'ha5) &&
        !((state == 4 || state == 5) && skip);

    always @(posedge clk) begin
        if (rx_valid)
            timeout_count <= 0;
        else if (binary_mode || state != 0) begin
            if (timeout_count == TIMEOUT - 1) begin
                binary_mode <= 0;
                binary_has_data <= 0;
                state <= 0;
                skip <= 0;
                timeout_count <= 0;
            end else timeout_count <= timeout_count + 1'b1;
        end else timeout_count <= 0;
        if (rx_valid) begin
            if (binary_mode) begin
                if (rx_data == 0) begin
                    if (binary_has_data) binary_mode <= 0;
                    binary_has_data <= 0;
                end else binary_has_data <= 1;
            end else case (state)
                0: if (rx_data == 0) begin
                    binary_mode <= 1;
                    binary_has_data <= 0;
                end else if (rx_data == 8'ha5) state <= 1;
                1: state <= 2;
                2: begin command <= rx_data; state <= 3; end
                3: begin
                    remaining <= rx_data;
                    skip <= rx_data > 16 || (rx_data == 0 &&
                        command != 8'h03 && command != 8'h04 && command != 8'h09 &&
                        command != 8'h14);
                    state <= rx_data == 0 ? 5 : 4;
                end
                4: begin
                    remaining <= remaining - 1'b1;
                    if (remaining == 1) state <= 5;
                end
                5: begin state <= 0; skip <= 0; end
                default: state <= 0;
            endcase
        end
    end
endmodule

`default_nettype wire
