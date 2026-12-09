`timescale 1ns/1ps
`default_nettype none

module sdram_selftest_sim;
    reg clk = 0, reset = 1, initialized = 0;
    wire valid, write, testing, passed, failed;
    wire [22:0] address;
    wire [7:0] write_data;
    reg ready = 1, done = 0;
    reg [7:0] read_data;
    reg [7:0] memory [0:255];
    reg pending = 0, pending_write;
    reg [7:0] pending_address, pending_data;
    reg alias_fault = 0, corrupt_fault = 0;
    integer operations, retention_cycles, bit_index;
    reg retention_seen;
    always #5 clk = ~clk;

    sdram_selftest #(.ADDRESS_BITS(8), .RETENTION_CYCLES(20)) dut (
        .clk(clk), .reset(reset), .initialized(initialized),
        .valid(valid), .write(write), .address(address), .write_data(write_data),
        .ready(ready), .done(done), .read_data(read_data),
        .started(testing), .passed(passed), .failed(failed)
    );

    always @(posedge clk) begin
        if (reset) begin
            done <= 0;
            pending <= 0;
            ready <= 1;
            operations <= 0;
            retention_cycles <= 0;
            retention_seen <= 0;
        end else begin
            done <= 0;
            if (dut.state == 3) begin
                retention_cycles <= retention_cycles + 1;
                retention_seen <= 1;
                if (valid) $fatal(1, "Request during retention");
            end
            if (valid && ready) begin
                pending <= 1;
                ready <= 0;
                pending_write <= write;
                pending_address <= alias_fault ? {1'b0, address[6:0]} : address[7:0];
                pending_data <= write_data;
                operations <= operations + 1;
            end else if (pending) begin
                pending <= 0;
                ready <= 1;
                done <= 1;
                if (pending_write) memory[pending_address] <= pending_data;
                else read_data <= memory[pending_address] ^ (corrupt_fault ? 8'h01 : 8'h00);
            end
        end
    end

    task restart;
        begin
            @(negedge clk); reset = 1; initialized = 0;
            repeat (3) @(negedge clk);
            reset = 0;
            repeat (3) @(negedge clk);
            if (testing || valid || passed || failed) $fatal(1, "Started before initialization");
            initialized = 1;
        end
    endtask

    initial begin
        for (bit_index = 0; bit_index < 23; bit_index = bit_index + 1)
            if ({dut.pattern_data(4, 23'b1 << bit_index),
                 dut.pattern_data(5, 23'b1 << bit_index),
                 dut.pattern_data(6, 23'b1 << bit_index)} ==
                {dut.pattern_data(4, 23'b0), dut.pattern_data(5, 23'b0),
                 dut.pattern_data(6, 23'b0)})
                $fatal(1, "Address bit %0d is not covered", bit_index);
        restart();
        wait(passed || failed);
        if (!passed || failed || operations != 4096 || !retention_seen || retention_cycles != 20)
            $fatal(1, "Successful test incomplete: ops=%0d wait=%0d", operations, retention_cycles);
        alias_fault = 1;
        restart();
        wait(passed || failed);
        if (!failed || passed) $fatal(1, "Address alias not detected");
        alias_fault = 0;
        corrupt_fault = 1;
        restart();
        wait(passed || failed);
        if (!failed || passed) $fatal(1, "Read corruption not detected");
        $display("PASS: SDRAM self-test full sweep, retention, alias and corruption detection");
        $finish;
    end
    initial begin #2000000; $fatal(1, "self-test timeout"); end
endmodule
`default_nettype wire
