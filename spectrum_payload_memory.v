`default_nettype none

module spectrum_payload_memory(
    input wire clk,
    input wire write_enable,
    input wire [6:0] write_address,
    input wire [7:0] write_data,
    input wire [6:0] read_address,
    output wire [7:0] read_data
);
    wire [3:0] low_nibble [0:4];
    wire [3:0] high_nibble [0:4];
    genvar bank;

    generate
        for (bank = 0; bank < 5; bank = bank + 1) begin: banks
            wire bank_write_enable =
                write_enable && write_address[6:4] == bank;

            RAM16SDP4 low_memory (
                .DO(low_nibble[bank]),
                .DI(write_data[3:0]),
                .WAD(write_address[3:0]),
                .RAD(read_address[3:0]),
                .WRE(bank_write_enable),
                .CLK(clk)
            );
            RAM16SDP4 high_memory (
                .DO(high_nibble[bank]),
                .DI(write_data[7:4]),
                .WAD(write_address[3:0]),
                .RAD(read_address[3:0]),
                .WRE(bank_write_enable),
                .CLK(clk)
            );
        end
    endgenerate

    assign read_data = {
        high_nibble[read_address[6:4]],
        low_nibble[read_address[6:4]]
    };
endmodule

`default_nettype wire
