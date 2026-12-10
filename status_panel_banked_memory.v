`default_nettype none

module status_panel_banked_memory(
    input wire write_clk,
    input wire write_enable,
    input wire write_bank,
    input wire [3:0] write_object,
    input wire [4:0] write_offset,
    input wire [7:0] write_data,
    input wire order_write_enable,
    input wire order_write_bank,
    input wire [3:0] order_write_address,
    input wire [3:0] order_write_data,
    input wire [3:0] work_address,
    output reg [87:0] work_descriptor = 0,
    input wire read_clk,
    input wire read_bank,
    input wire [3:0] order_address,
    output reg [3:0] order_data = 0,
    input wire [3:0] read_object,
    output reg [87:0] descriptor = 0,
    input wire [7:0] text_address,
    output reg [7:0] text_data = 0
);
    wire [87:0] descriptor_bank [0:1];
    wire [7:0] text_bank [0:1][0:15];
    wire [3:0] order_bank [0:1];
    genvar bank, field, slot;

    generate
        for (bank = 0; bank < 2; bank = bank + 1) begin: banks
            RAM16SDP4 order_memory (
                .DO(order_bank[bank]), .DI(order_write_data),
                .WAD(order_write_address), .RAD(order_address),
                .WRE(order_write_enable && order_write_bank == bank),
                .CLK(write_clk)
            );
            for (field = 0; field < 11; field = field + 1) begin: fields
                wire enable_field = write_enable && write_bank == bank &&
                                    write_offset == field;
                RAM16SDP4 low (
                    .DO(descriptor_bank[bank][field*8 +: 4]),
                    .DI(write_data[3:0]), .WAD(write_object),
                    .RAD(read_bank == bank ? read_object : work_address),
                    .WRE(enable_field), .CLK(write_clk)
                );
                RAM16SDP4 high (
                    .DO(descriptor_bank[bank][field*8+4 +: 4]),
                    .DI(write_data[7:4]), .WAD(write_object),
                    .RAD(read_bank == bank ? read_object : work_address),
                    .WRE(enable_field), .CLK(write_clk)
                );
            end
            for (slot = 0; slot < 16; slot = slot + 1) begin: text_slots
                wire enable_text = write_enable && write_bank == bank &&
                                   write_object == slot && write_offset >= 11 &&
                                   write_offset <= 26;
                wire [3:0] text_write_address = write_offset[3:0] - 4'd11;
                RAM16SDP4 low (
                    .DO(text_bank[bank][slot][3:0]),
                    .DI(write_data[3:0]), .WAD(text_write_address),
                    .RAD(text_address[3:0]), .WRE(enable_text), .CLK(write_clk)
                );
                RAM16SDP4 high (
                    .DO(text_bank[bank][slot][7:4]),
                    .DI(write_data[7:4]), .WAD(text_write_address),
                    .RAD(text_address[3:0]), .WRE(enable_text), .CLK(write_clk)
                );
            end
        end
    endgenerate

    always @(posedge read_clk) begin
        order_data <= order_bank[read_bank];
        descriptor <= descriptor_bank[read_bank];
        text_data <= text_bank[read_bank][text_address[7:4]];
    end
    always @(posedge write_clk)
        work_descriptor <= descriptor_bank[~read_bank];
endmodule

`default_nettype wire
