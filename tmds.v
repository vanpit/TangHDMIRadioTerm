`default_nettype none

module tmds(
    input wire clk,
    input wire reset,
    input wire active,
    input wire [1:0] control,
    input wire [7:0] data,
    output reg [9:0] encoded
);
    integer i;
    reg [3:0] ones;
    reg [8:0] q;
    reg [3:0] q_ones;
    reg signed [5:0] balance;
    reg signed [5:0] difference;

    always @* begin
        ones = 0;
        for (i = 0; i < 8; i = i + 1)
            ones = ones + data[i];
        q[0] = data[0];
        q[8] = !(ones > 4 || (ones == 4 && !data[0]));
        for (i = 1; i < 8; i = i + 1)
            q[i] = q[8] ? q[i-1] ^ data[i] : q[i-1] ~^ data[i];
        q_ones = 0;
        for (i = 0; i < 8; i = i + 1)
            q_ones = q_ones + q[i];
        difference = $signed({1'b0, q_ones, 1'b0}) - 6'sd8;
    end

    always @(posedge clk) begin
        if (reset) begin
            balance <= 0;
            encoded <= 10'b1101010100;
        end else if (!active) begin
            balance <= 0;
            case (control)
                2'b00: encoded <= 10'b1101010100;
                2'b01: encoded <= 10'b0010101011;
                2'b10: encoded <= 10'b0101010100;
                2'b11: encoded <= 10'b1010101011;
            endcase
        end else if (balance == 0 || difference == 0) begin
            encoded <= {~q[8], q[8], q[8] ? q[7:0] : ~q[7:0]};
            balance <= balance + (q[8] ? difference : -difference);
        end else if ((balance > 0 && difference > 0) ||
                     (balance < 0 && difference < 0)) begin
            encoded <= {1'b1, q[8], ~q[7:0]};
            balance <= balance - difference + (q[8] ? 6'sd2 : 6'sd0);
        end else begin
            encoded <= {1'b0, q[8], q[7:0]};
            balance <= balance + difference - (q[8] ? 6'sd0 : 6'sd2);
        end
    end
endmodule

`default_nettype wire
