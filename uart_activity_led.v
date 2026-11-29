`default_nettype none

module uart_activity_led #(
    parameter integer HOLD_CYCLES = 2700000
) (
    input wire clk,
    input wire activity,
    output wire led_n
);
    reg [31:0] remaining = 0;

    always @(posedge clk) begin
        if (activity)
            remaining <= HOLD_CYCLES;
        else if (remaining != 0)
            remaining <= remaining - 1'b1;
    end

    assign led_n = (remaining == 0);
endmodule

`default_nettype wire
