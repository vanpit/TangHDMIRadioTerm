`timescale 1ns/1ps
`default_nettype none

module sdram_burst_sim;
    reg clk = 0, reset = 1, valid = 0, write = 0;
    reg [22:0] address = 0;
    reg [7:0] write_data = 0;
    wire ready, done, initialized, read_word_valid;
    wire [7:0] read_data;
    wire [31:0] read_word, dq;
    wire [22:0] read_word_address;
    wire [10:0] a;
    wire [1:0] ba;
    wire cs, we, ras, cas, sdram_clk, cke;
    wire [3:0] dqm;
    reg [31:0] memory [0:255];
    reg [31:0] dq_out;
    reg dq_enable = 0;
    reg [2:0] read_delay = 0;
    reg [3:0] remaining = 0;
    reg [7:0] column = 0;
    integer i, beat_count = 0, refreshes = 0;
    integer cycle_count = 0, deadline_start, transaction, read_command_cycle = 0;
    reg legacy_model = 0;
    reg [22:0] expected_base = 0;
    reg mode_seen = 0;
    reg capture = 0;
    reg [31:0] captured [0:7];

    always #5 clk = ~clk;
    always @(posedge clk) cycle_count <= cycle_count + 1;
    assign dq = dq_enable ? dq_out : 32'bz;

    sdram_manager #(.CLOCK_HZ(100000), .REFRESH_CYCLES(80),
                    .READ_BURST_8(1)) dut (
        .clk(clk), .clk_sdram(~clk), .reset(reset),
        .valid(valid), .write(write), .address(address), .write_data(write_data),
        .ready(ready), .done(done), .read_data(read_data),
        .read_word_valid(read_word_valid), .read_word(read_word),
        .read_word_address(read_word_address),
        .initialized(initialized), .SDRAM_DQ(dq), .SDRAM_A(a),
        .SDRAM_BA(ba), .SDRAM_nCS(cs), .SDRAM_nWE(we),
        .SDRAM_nRAS(ras), .SDRAM_nCAS(cas), .SDRAM_CLK(sdram_clk),
        .SDRAM_CKE(cke), .SDRAM_DQM(dqm)
    );

    always @(posedge sdram_clk) begin
        if (read_delay != 0) begin
            read_delay <= read_delay - 1'b1;
            if (read_delay == 1) begin
                dq_out <= memory[column];
                dq_enable <= 1;
                column <= column + 1'b1;
                remaining <= 7;
            end
        end else if (remaining != 0) begin
            dq_out <= memory[column];
            column <= column + 1'b1;
            remaining <= remaining - 1'b1;
        end else begin
            dq_enable <= 0;
        end
        if (!cs && cke) begin
            case ({ras, cas, we})
                3'b000: begin
                    if (a[9] != 1 || a[6:4] != 3'b010 || a[3] != 0 ||
                        a[2:0] != 3'b011)
                        $fatal(1, "Incorrect SDRAM burst mode %h", a);
                    mode_seen <= 1;
                end
                3'b100: for (i = 0; i < 4; i = i + 1)
                    if (!dqm[i]) memory[a[7:0]][i*8 +: 8] <= dq[i*8 +: 8];
                3'b101: begin
                    column <= a[7:0];
                    read_delay <= legacy_model ? 2 : 1;
                    read_command_cycle = cycle_count;
                end
                3'b001: if (initialized) refreshes <= refreshes + 1;
                default: ;
            endcase
        end
    end

    always @(negedge clk) begin
        if (capture && read_word_valid) begin
            if (beat_count >= 8) $fatal(1, "Too many burst beats");
            if (read_word_address !== expected_base + beat_count * 4)
                $fatal(1, "Beat %0d address %h expected %h", beat_count,
                       read_word_address, expected_base + beat_count * 4);
            if (cycle_count - read_command_cycle != beat_count + 2)
                $fatal(1, "Beat %0d at unexpected cycle %0d", beat_count,
                       cycle_count - read_command_cycle);
            captured[beat_count] = read_word;
            beat_count = beat_count + 1;
        end
    end

    task transact;
        input reg wr;
        input [22:0] addr;
        input [7:0] data;
        begin
            @(negedge clk);
            while (!ready) @(negedge clk);
            address = addr;
            write = wr;
            write_data = data;
            valid = 1;
            @(negedge clk);
            valid = 0;
            wait(done);
            @(negedge clk);
        end
    endtask

    initial begin
        legacy_model = $test$plusargs("legacy_model");
        for (i = 0; i < 256; i = i + 1) memory[i] = 32'h12340000 + i;
        repeat (5) @(negedge clk);
        reset = 0;
        wait(initialized);
        if (!mode_seen) $fatal(1, "Burst mode not configured");
        transact(1, 23'd5, 8'hcd);
        if (memory[1] !== 32'h1234cd01 || memory[2] !== 32'h12340002)
            $fatal(1, "Single-byte write modified unexpected locations");
        capture = 1;
        beat_count = 0;
        expected_base = 0;
        transact(0, 0, 0);
        capture = 0;
        if (beat_count != 8) $fatal(1, "Expected 8 beats, got %0d", beat_count);
        for (i = 0; i < 8; i = i + 1)
            if (captured[i] !== (legacy_model ?
                (i == 0 ? 32'bz : memory[i-1]) : memory[i]))
                $fatal(1, "Beat %0d: got %h for legacy_model=%0d", i, captured[i], legacy_model);
        capture = 1;
        beat_count = 0;
        expected_base = 992;
        transact(0, 23'd992, 0);
        capture = 0;
        if (beat_count != 8) $fatal(1, "Expected 8 beats at row end");
        for (i = 0; i < 8; i = i + 1)
            if (captured[i] !== (legacy_model ?
                (i == 0 ? 32'bz : memory[247+i]) : memory[248+i]))
                $fatal(1, "Row-end beat %0d mismatch", i);
        deadline_start = cycle_count;
        for (transaction = 0; transaction < 36; transaction = transaction + 1) begin
            transact(0, (transaction * 32) & 23'h3ff, 0);
            if (transaction == 12 || transaction == 24)
                transact(1, 23'd5, 8'hcd);
        end
        if (cycle_count - deadline_start > 600)
            $fatal(1, "Line reads missed deadline: %0d cycles",
                   cycle_count - deadline_start);
        repeat (250) @(negedge clk);
        if (refreshes < 2) $fatal(1, "Refresh stopped in burst mode");
        $display("PASS: SDRAM burst timing, writes and refresh (legacy_model=%0d)", legacy_model);
        $finish;
    end
    initial begin #200000; $fatal(1, "Burst test timeout"); end
endmodule

`default_nettype wire
