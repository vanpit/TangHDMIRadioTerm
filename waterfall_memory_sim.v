`timescale 1ns/1ps
`default_nettype none

module waterfall_memory_sim;
    reg clk = 0, reset = 1, frame_tick = 0, clear_request = 0;
    reg [31:0] range_id = 32'd42, line_range_id = 32'd42;
    reg line_pending = 0, read_request = 0, read_bank = 0;
    reg [2:0] read_row = 0;
    wire line_release, read_ready, read_done, read_has_data;
    wire [10:0] stage_address;
    reg [7:0] stage_data = 0;
    reg [7:0] stage [0:63];
    wire buffer_write, buffer_bank;
    wire [8:0] buffer_address;
    wire [31:0] buffer_data;
    wire memory_valid, memory_write;
    wire [22:0] memory_address;
    wire [7:0] memory_write_data;
    reg memory_busy = 0, memory_done = 0, read_word_valid = 0;
    reg [31:0] read_word = 0;
    reg [22:0] read_word_address = 0;
    reg [7:0] memory [0:255];
    reg [31:0] buffer [0:15];
    reg request_write;
    reg [22:0] request_address;
    reg [3:0] beat;
    integer i, k, concurrent_reads = 0;
    always #5 clk = ~clk;

    waterfall_memory #(.LINE_SAMPLES(64), .HISTORY_LINES(3), .SLOT_BITS(3)) dut (
        .clk(clk), .reset(reset), .frame_tick(frame_tick), .clear_request(clear_request),
        .range_id(range_id), .range_valid(1'b1),
        .line_pending(line_pending), .line_range_id(line_range_id),
        .line_release(line_release), .stage_address(stage_address), .stage_data(stage_data),
        .read_request(read_request), .read_row(read_row), .read_bank(read_bank),
        .read_ready(read_ready), .read_done(read_done), .read_has_data(read_has_data),
        .buffer_write(buffer_write), .buffer_bank(buffer_bank),
        .buffer_address(buffer_address), .buffer_data(buffer_data),
        .memory_valid(memory_valid), .memory_write(memory_write),
        .memory_address(memory_address), .memory_write_data(memory_write_data),
        .memory_ready(!memory_busy), .memory_done(memory_done),
        .read_word_valid(read_word_valid), .read_word(read_word),
        .read_word_address(read_word_address)
    );

    always @(posedge clk) begin
        stage_data <= stage[stage_address];
        memory_done <= 0;
        read_word_valid <= 0;
        if (buffer_write) buffer[buffer_address] <= buffer_data;
        if (!memory_busy && memory_valid) begin
            memory_busy <= 1;
            request_write <= memory_write;
            request_address <= memory_address;
            beat <= 0;
            if (memory_write) memory[memory_address] <= memory_write_data;
        end else if (memory_busy) begin
            if (request_write) begin
                memory_done <= 1;
                memory_busy <= 0;
            end else begin
                read_word <= {memory[request_address + beat * 4 + 3],
                              memory[request_address + beat * 4 + 2],
                              memory[request_address + beat * 4 + 1],
                              memory[request_address + beat * 4]};
                read_word_address <= request_address + beat * 4;
                read_word_valid <= 1;
                if (beat == 7) begin
                    memory_done <= 1;
                    memory_busy <= 0;
                end else beat <= beat + 1'b1;
            end
        end
    end

    task publish_frame;
        begin
            @(negedge clk); frame_tick = 1;
            @(negedge clk); frame_tick = 0;
        end
    endtask

    task start_line;
        input [7:0] value;
        begin
            for (i = 0; i < 64; i = i + 1) stage[i] = value + i;
            @(negedge clk); line_pending = 1;
        end
    endtask

    task finish_line;
        begin
            wait(line_release);
            @(negedge clk); line_pending = 0;
            wait(!line_release);
        end
    endtask

    task read_and_check;
        input [2:0] row;
        input [7:0] value;
        begin
            wait(read_ready);
            @(negedge clk); read_row = row; read_request = 1;
            @(negedge clk); read_request = 0;
            wait(read_done);
            @(negedge clk);
            if (!read_has_data) $fatal(1, "Missing row %0d", row);
            for (k = 0; k < 16; k = k + 1)
                if (buffer[k] !== {8'(value + k*4 + 3), 8'(value + k*4 + 2),
                                   8'(value + k*4 + 1), 8'(value + k*4)})
                    $fatal(1, "Row %0d word %0d incorrect: %h", row, k, buffer[k]);
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        reset = 0;
        start_line(8'h10);
        finish_line();
        publish_frame();
        read_and_check(0, 8'h10);
        start_line(8'h80);
        repeat (40) @(negedge clk);
        read_and_check(0, 8'h10);
        concurrent_reads = concurrent_reads + 1;
        finish_line();
        publish_frame();
        read_and_check(0, 8'h80);
        read_and_check(1, 8'h10);
        start_line(8'h40); finish_line(); publish_frame();
        start_line(8'h20); finish_line(); publish_frame();
        read_and_check(0, 8'h20);
        read_and_check(1, 8'h40);
        read_and_check(2, 8'h80);
        start_line(8'h60);
        repeat (20) @(negedge clk);
        clear_request = 1;
        @(negedge clk); clear_request = 0;
        finish_line();
        publish_frame();
        wait(read_ready);
        @(negedge clk); read_row = 0; read_request = 1;
        @(negedge clk); read_request = 0;
        wait(read_done);
        @(negedge clk);
        if (read_has_data || concurrent_reads != 1)
            $fatal(1, "Clear or concurrent read failed");
        $display("PASS: SDRAM line scheduler, concurrent access, wrap and range clear");
        $finish;
    end
    initial begin #200000; $fatal(1, "Waterfall memory timeout"); end
endmodule

`default_nettype wire
