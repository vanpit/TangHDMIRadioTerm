`timescale 1ns/1ps
`default_nettype none
module waterfall_pixel_fetch_sim;
    reg clk = 0, reset = 1, line_start = 0, enable = 1, memory_online = 1;
    reg [11:0] y = 0;
    reg ack_toggle = 0, ack_has_data = 1;
    wire frame_toggle, request_toggle, request_bank, display_bank, display_valid;
    wire [6:0] request_row;
    integer n;
    always #5 clk = ~clk;
    waterfall_pixel_fetch dut (
        .clk(clk), .reset(reset), .line_start(line_start), .y(y), .v_active(12'd8),
        .top(12'd3), .bottom(12'd6), .enable(enable), .memory_online(memory_online),
        .frame_toggle(frame_toggle), .request_toggle(request_toggle),
        .request_row(request_row), .request_bank(request_bank),
        .ack_toggle(ack_toggle), .ack_has_data(ack_has_data),
        .display_bank(display_bank), .display_valid(display_valid)
    );
    task start_line;
        input [11:0] row;
        begin
            @(negedge clk); y = row; line_start = 1;
            @(negedge clk); line_start = 0;
        end
    endtask
    task complete_request;
        begin
            repeat (3) @(negedge clk);
            ack_toggle = request_toggle;
            repeat (4) @(negedge clk);
        end
    endtask
    initial begin
        repeat (3) @(negedge clk); reset = 0;
        start_line(2);
        if (request_row != 0 || request_bank != 0) $fatal(1, "First prefetch");
        complete_request();
        start_line(3);
        if (!display_valid || display_bank != 0 || request_row != 1 || request_bank != 1)
            $fatal(1, "First line not presented");
        complete_request();
        start_line(4);
        if (!display_valid || display_bank != 1 || request_row != 2 || request_bank != 0)
            $fatal(1, "Second line not presented");
        ack_has_data = 0;
        complete_request();
        start_line(5);
        if (display_valid) $fatal(1, "Missing row should be blank");
        start_line(8);
        if (!frame_toggle) $fatal(1, "Frame toggle missing");
        memory_online = 0;
        repeat (3) @(negedge clk);
        if (display_valid) $fatal(1, "Memory loss did not blank line");
        $display("PASS: line prefetch handshake, bank switching and missing data");
        $finish;
    end
endmodule
`default_nettype wire
