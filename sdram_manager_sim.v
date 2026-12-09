`timescale 1ns/1ps
`default_nettype none

module sdram_manager_sim;
    reg clk = 0, reset = 1, valid = 0, write = 0;
    reg [22:0] address = 0;
    reg [7:0] write_data = 0;
    wire ready, done, initialized;
    wire [7:0] read_data;
    wire [31:0] dq;
    wire [10:0] a;
    wire [1:0] ba;
    wire cs, we, ras, cas, sdram_clk, cke;
    wire [3:0] dqm;
    reg [31:0] mem [0:2097151];
    reg [10:0] row;
    reg [1:0] bank;
    reg [31:0] dq_out;
    reg dq_enable = 0;
    reg [2:0] read_delay = 0;
    reg [31:0] read_word;
    integer refreshes = 0, since_refresh = 0, i, j;
    reg track_refresh = 0;
    assign dq = dq_enable ? dq_out : 32'bz;
    always #5 clk = ~clk;

    sdram_manager dut (
        .clk(clk), .clk_sdram(~clk), .reset(reset),
        .valid(valid), .write(write), .address(address), .write_data(write_data),
        .ready(ready), .done(done), .read_data(read_data), .initialized(initialized),
        .SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_BA(ba),
        .SDRAM_nCS(cs), .SDRAM_nWE(we), .SDRAM_nRAS(ras),
        .SDRAM_nCAS(cas), .SDRAM_CLK(sdram_clk), .SDRAM_CKE(cke),
        .SDRAM_DQM(dqm)
    );

    always @(posedge sdram_clk) begin
        if (track_refresh) begin
            since_refresh = since_refresh + 1;
            if (since_refresh > 220) $fatal(1, "Refresh deadline missed");
        end
        if (read_delay != 0) begin
            read_delay <= read_delay - 1'b1;
            if (read_delay == 1) begin
                dq_out <= read_word;
                dq_enable <= 1;
            end
        end else dq_enable <= 0;
        if (!cs && cke) begin
            case ({ras, cas, we})
                3'b011: begin row <= a; bank <= ba; end
                3'b100: for (i = 0; i < 4; i = i + 1)
                    if (!dqm[i]) mem[{bank, row, a[7:0]}][i*8 +: 8] <= dq[i*8 +: 8];
                3'b101: begin
                    read_word <= mem[{bank, row, a[7:0]}];
                    read_delay <= 2;
                end
                3'b001: if (track_refresh) begin
                    refreshes = refreshes + 1;
                    since_refresh = 0;
                end
            endcase
        end
    end

    task transact;
        input reg wr;
        input [22:0] addr;
        input [7:0] value;
        begin
            @(negedge clk);
            valid = 1; write = wr; address = addr; write_data = value;
            while (!ready) @(negedge clk);
            @(negedge clk); valid = 0;
            wait(done);
            #1;
            if (!wr && read_data !== value)
                $fatal(1, "read %h expected %h at %h", read_data, value, addr);
        end
    endtask

    initial begin
        repeat (5) @(negedge clk);
        reset = 0;
        wait(initialized);
        track_refresh = 1;
        transact(1, 23'h000000, 8'h12);
        transact(1, 23'h200401, 8'h34);
        transact(1, 23'h400802, 8'h56);
        transact(1, 23'h7fffff, 8'h78);
        repeat (650) @(negedge clk);
        if (refreshes < 3) $fatal(1, "No autonomous idle refresh");
        transact(0, 23'h000000, 8'h12);
        transact(0, 23'h200401, 8'h34);
        transact(0, 23'h400802, 8'h56);
        transact(0, 23'h7fffff, 8'h78);
        for (j = 0; j < 80; j = j + 1)
            transact(1, 23'h100000 + j, j);
        $display("PASS: SDRAM pin commands, four banks, byte masks and autonomous refresh");
        $finish;
    end
    initial begin #200000; $fatal(1, "manager timeout"); end
endmodule
`default_nettype wire
