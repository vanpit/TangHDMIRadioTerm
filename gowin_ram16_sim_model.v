`default_nettype none

module RAM16SDP4(
    output wire [3:0] DO,
    input wire [3:0] DI,
    input wire [3:0] WAD,
    input wire [3:0] RAD,
    input wire WRE,
    input wire CLK
);
    reg [3:0] memory [0:15];
    assign DO = memory[RAD];

    always @(posedge CLK) begin
        if (WRE)
            memory[WAD] <= DI;
    end
endmodule

`default_nettype wire
