`timescale 1ns/1ps
`default_nettype none
module waterfall_sdram_deadline_sim;
    reg clk = 0, reset = 1, frame_tick = 0, line_pending = 0, read_request = 0;
    wire initialized, ready, done, word_valid;
    wire [31:0] word_data;
    wire [22:0] word_address;
    wire mem_valid, mem_write;
    wire [22:0] mem_address;
    wire [7:0] mem_write_data;
    wire line_release, read_ready, read_done, read_has_data;
    wire [10:0] stage_address;
    reg [7:0] stage_data = 0, stage_value = 0;
    wire buffer_write, buffer_bank;
    wire [8:0] buffer_address;
    wire [31:0] buffer_data;
    reg [31:0] buffer [0:287], memory [0:1023], dq_out;
    wire [31:0] dq;
    wire [10:0] a;
    wire [1:0] ba;
    wire cs, we, ras, cas, sdram_clk, cke;
    wire [3:0] dqm;
    reg dq_enable = 0;
    reg [10:0] row;
    reg [7:0] column;
    reg [2:0] read_delay = 0;
    reg [3:0] remaining = 0;
    integer i, cycle = 0, deadline_start, elapsed, line, worst = 0;
    always #5 clk = ~clk;
    assign dq = dq_enable ? dq_out : 32'bz;
    always @(posedge clk) begin
        cycle <= cycle + 1;
        stage_data <= stage_value + stage_address[7:0];
        if (buffer_write) buffer[buffer_address] <= buffer_data;
    end
    sdram_manager #(.CLOCK_HZ(100000), .REFRESH_CYCLES(200), .READ_BURST_8(1)) manager (
        .clk(clk), .clk_sdram(~clk), .reset(reset),
        .valid(mem_valid), .write(mem_write), .address(mem_address),
        .write_data(mem_write_data), .ready(ready), .done(done), .read_data(),
        .read_word_valid(word_valid), .read_word(word_data),
        .read_word_address(word_address), .initialized(initialized),
        .SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_BA(ba), .SDRAM_nCS(cs),
        .SDRAM_nWE(we), .SDRAM_nRAS(ras), .SDRAM_nCAS(cas),
        .SDRAM_CLK(sdram_clk), .SDRAM_CKE(cke), .SDRAM_DQM(dqm)
    );
    waterfall_memory scheduler (
        .clk(clk), .reset(reset), .frame_tick(frame_tick), .clear_request(1'b0),
        .range_id(32'd1), .range_valid(1'b1),
        .line_pending(line_pending), .line_range_id(32'd1), .line_release(line_release),
        .stage_address(stage_address), .stage_data(stage_data),
        .read_request(read_request), .read_row(7'd0), .read_bank(1'b0),
        .read_ready(read_ready), .read_done(read_done), .read_has_data(read_has_data),
        .buffer_write(buffer_write), .buffer_bank(buffer_bank),
        .buffer_address(buffer_address), .buffer_data(buffer_data),
        .memory_valid(mem_valid), .memory_write(mem_write), .memory_address(mem_address),
        .memory_write_data(mem_write_data), .memory_ready(ready), .memory_done(done),
        .read_word_valid(word_valid), .read_word(word_data),
        .read_word_address(word_address)
    );
    always @(posedge sdram_clk) begin
        if (read_delay != 0) begin
            read_delay <= read_delay - 1'b1;
            if (read_delay == 1) begin
                dq_out <= memory[{row[1:0], column}];
                dq_enable <= 1;
                column <= column + 1'b1;
                remaining <= 7;
            end
        end else if (remaining != 0) begin
            dq_out <= memory[{row[1:0], column}];
            column <= column + 1'b1;
            remaining <= remaining - 1'b1;
        end else dq_enable <= 0;
        if (!cs && cke) case ({ras, cas, we})
            3'b011: row <= a;
            3'b100: for (i = 0; i < 4; i = i + 1)
                if (!dqm[i]) memory[{row[1:0], a[7:0]}][i*8 +: 8] <= dq[i*8 +: 8];
            // Explicit earlier-DQ hypothesis; not an independent SDRAM model.
            3'b101: begin column <= a[7:0]; read_delay <= 1; end
            default: ;
        endcase
    end
    initial begin
        repeat (5) @(negedge clk); reset = 0;
        wait(initialized);
        @(negedge clk); line_pending = 1;
        wait(line_release);
        @(negedge clk); line_pending = 0;
        repeat (3) @(negedge clk);
        frame_tick = 1;
        @(negedge clk); frame_tick = 0;
        wait(!line_release);
        repeat (5) @(negedge clk);
        stage_value = 8'h80;
        line_pending = 1;
        repeat (20) @(negedge clk);
        for (line = 0; line < 72; line = line + 1) begin
            wait(read_ready);
            @(negedge clk); read_request = 1; deadline_start = cycle;
            @(negedge clk); read_request = 0;
            wait(read_done);
            @(negedge clk);
            elapsed = cycle - deadline_start;
            if (elapsed > worst) worst = elapsed;
            if (!read_has_data || elapsed > 585)
                $fatal(1, "Full line %0d took %0d memory clocks", line, elapsed);
            for (i = 0; i < 288; i = i + 1)
                if (buffer[i] !== {8'(i*4+3), 8'(i*4+2), 8'(i*4+1), 8'(i*4)})
                    $fatal(1, "Line %0d word %0d: %h", line, i, buffer[i]);
            repeat (600 - elapsed - 1) @(negedge clk);
        end
        wait(line_release);
        @(negedge clk); line_pending = 0;
        $display("PASS: 72 full-width reads with concurrent write and refresh; worst %0d clocks", worst);
        $finish;
    end
    initial begin #2000000; $fatal(1, "SDRAM line deadline test timeout"); end
endmodule
`default_nettype wire
