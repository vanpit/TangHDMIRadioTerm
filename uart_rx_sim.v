`timescale 1ns/1ps
`default_nettype none

module uart_rx_sim;
    reg clk = 0;
    reg rx = 1;
    wire [7:0] data;
    wire data_valid;
    reg [7:0] transmitted_byte = 8'hA5;
    reg saw_data_valid = 0;

    always #5 clk = ~clk;
    always @(posedge clk)
        if (data_valid)
            saw_data_valid <= 1;

    uart_rx #(.CLK_HZ(100), .BAUD(10)) dut (
        .clk(clk), .rx(rx), .data(data), .data_valid(data_valid)
    );

    task send_bit;
        input bit_value;
        integer ticks;
        begin
            rx = bit_value;
            for (ticks = 0; ticks < 10; ticks = ticks + 1)
                @(posedge clk);
        end
    endtask

    integer bit_number;
    initial begin
        send_bit(0);
        for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1)
            send_bit(transmitted_byte[bit_number]);
        send_bit(1);
        repeat (2) @(posedge clk);
        #1;
        if (!saw_data_valid || data !== 8'hA5)
            $fatal(1, "UART byte mismatch: %02x", data);
        $display("PASS: UART 8N1 receiver");
        $finish;
    end
endmodule

`default_nettype wire
