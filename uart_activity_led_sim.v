`timescale 1ns/1ps
`default_nettype none

module uart_activity_led_sim;
    reg clk = 0;
    reg activity = 0;
    wire led_n;

    always #5 clk = ~clk;

    uart_activity_led #(.HOLD_CYCLES(4)) dut (
        .clk(clk), .activity(activity), .led_n(led_n)
    );

    task tick;
        begin
            @(posedge clk);
            #1;
        end
    endtask

    initial begin
        tick;
        if (led_n !== 1'b1) $fatal(1, "LED must start off");
        @(negedge clk); activity = 1;
        tick;
        if (led_n !== 1'b0) $fatal(1, "Activity must turn LED on");
        @(negedge clk); activity = 0;
        repeat (3) tick;
        if (led_n !== 1'b0) $fatal(1, "LED turned off too early");
        @(negedge clk); activity = 1;
        tick;
        @(negedge clk); activity = 0;
        repeat (3) tick;
        if (led_n !== 1'b0) $fatal(1, "Activity must extend LED pulse");
        tick;
        if (led_n !== 1'b1) $fatal(1, "LED must turn off after timeout");
        $display("PASS: UART activity LED");
        $finish;
    end
endmodule

`default_nettype wire
