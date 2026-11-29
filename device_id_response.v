`default_nettype none

module device_id_response #(
    parameter integer CLK_HZ = 27000000,
    parameter integer BAUD = 115200
) (
    input wire clk,
    input wire request,
    output wire tx
);
    localparam [199:0] RESPONSE = {
        8'hA5, 8'h01, 8'h84, 8'h14, "TANG-HDMI-RADIO-TERM", 8'hD0
    };
    reg active = 1'b0;
    reg [4:0] byte_index = 0;
    wire tx_busy;
    wire start = active && !tx_busy;
    wire [7:0] tx_data = RESPONSE[199 - byte_index * 8 -: 8];

    uart_tx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) transmitter (
        .clk(clk), .data(tx_data), .start(start), .tx(tx), .busy(tx_busy)
    );

    always @(posedge clk) begin
        if (request && !active && !tx_busy) begin
            active <= 1'b1;
            byte_index <= 0;
        end else if (start) begin
            if (byte_index == 24)
                active <= 1'b0;
            else
                byte_index <= byte_index + 1'b1;
        end
    end
endmodule

`default_nettype wire
