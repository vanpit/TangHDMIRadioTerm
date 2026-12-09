`timescale 1ns/1ps
`default_nettype none
module uart_ascii_gate_sim;
    reg clk = 0, rx_valid = 0;
    reg [7:0] rx_data = 0;
    wire ascii_valid;
    wire [127:0] callsign;
    wire [4:0] callsign_length;
    integer i;
    always #5 clk = ~clk;
    uart_ascii_gate #(.CLK_HZ(1000)) gate (
        .clk(clk), .rx_data(rx_data), .rx_valid(rx_valid), .ascii_valid(ascii_valid)
    );
    callsign_protocol #(.CLK_HZ(1000)) parser (
        .clk(clk), .rx_data(rx_data), .rx_valid(ascii_valid),
        .callsign(callsign), .callsign_length(callsign_length)
    );
    task send_byte;
        input [7:0] value;
        begin
            @(negedge clk); rx_data = value; rx_valid = 1;
            @(negedge clk); rx_valid = 0;
        end
    endtask
    task callsign_a;
        begin
            send_byte(8'ha5); send_byte(1); send_byte(1); send_byte(1);
            send_byte("A"); send_byte(8'ha8);
        end
    endtask
    initial begin
        send_byte(0); send_byte(7);
        callsign_a();
        send_byte(0);
        repeat (3) @(negedge clk);
        if (callsign_length != 0) $fatal(1, "Binary payload changed callsign");
        send_byte(8'ha5); send_byte(1); send_byte(8'h0f); send_byte(68);
        callsign_a();
        for (i = 6; i < 68; i = i + 1) send_byte(8'h20);
        send_byte(0);
        callsign_a();
        repeat (3) @(negedge clk);
        if (callsign_length != 1 || callsign[127:120] != "A")
            $fatal(1, "ASCII gate failed to recover");
        $display("PASS: binary and long ASCII payloads cannot inject callsign commands");
        $finish;
    end
endmodule
`default_nettype wire
