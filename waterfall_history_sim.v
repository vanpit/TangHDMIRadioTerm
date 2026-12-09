`timescale 1ns/1ps
`default_nettype none

module waterfall_history_sim;
    reg clk = 0, reset = 1, frame_tick = 0, clear_request = 0;
    reg line_start = 0, line_finished = 0;
    wire line_ready;
    wire [2:0] write_slot, head, count;
    integer n;
    always #5 clk = ~clk;

    waterfall_history #(.HISTORY_LINES(3), .SLOT_BITS(3)) dut (
        .clk(clk), .reset(reset), .frame_tick(frame_tick),
        .clear_request(clear_request), .line_start(line_start),
        .line_finished(line_finished), .line_ready(line_ready),
        .write_slot(write_slot), .head(head), .count(count)
    );

    task start_line;
        input [2:0] expected_slot;
        begin
            @(negedge clk);
            if (!line_ready) $fatal(1, "Writer unexpectedly blocked");
            line_start = 1;
            @(negedge clk);
            line_start = 0;
            if (write_slot !== expected_slot)
                $fatal(1, "Slot %0d, expected %0d", write_slot, expected_slot);
        end
    endtask

    task finish_line;
        begin
            @(negedge clk);
            line_finished = 1;
            @(negedge clk);
            line_finished = 0;
        end
    endtask

    task next_frame;
        begin
            @(negedge clk);
            frame_tick = 1;
            @(negedge clk);
            frame_tick = 0;
        end
    endtask

    initial begin
        repeat (2) @(negedge clk);
        reset = 0;
        for (n = 0; n < 7; n = n + 1) begin
            start_line(n % 4);
            if (n != 0 && head !== ((n - 1) % 4))
                $fatal(1, "Head changed while writing");
            finish_line();
            if (line_ready) $fatal(1, "Unpublished slot may be overwritten");
            if (n != 0 && head !== ((n - 1) % 4))
                $fatal(1, "Head changed before frame boundary");
            next_frame();
            if (head !== (n % 4) || count !== (n < 3 ? n + 1 : 3))
                $fatal(1, "Incorrect committed history after line %0d", n);
        end
        next_frame();
        if (head != 2 || count != 3)
            $fatal(1, "History moved without a completed line");
        start_line(3);
        @(negedge clk);
        clear_request = 1;
        @(negedge clk);
        clear_request = 0;
        if (head != 2 || count != 3)
            $fatal(1, "Clear changed active frame");
        next_frame();
        if (head != 3 || count != 0 || line_ready)
            $fatal(1, "Clear or in-flight cancellation failed");
        finish_line();
        next_frame();
        if (head != 3 || count != 0 || !line_ready)
            $fatal(1, "Cancelled old-range line was published");
        start_line(0);
        finish_line();
        next_frame();
        if (head != 0 || count != 1)
            $fatal(1, "New range did not resume");
        $display("PASS: history publication, wrap, clear and in-flight cancellation");
        $finish;
    end
endmodule

`default_nettype wire
