`timescale 1ns/1ps
module logo_rom_equivalence_sim;
    `include "logo_size.vh"
    reg clk = 0, reset = 0;
    reg [15:0] address = 0;
    reg [15:0] expected [0:LOGO_ROM_WORDS-1];
    reg [31:0] random_state = 32'h12345678;
    integer i;

    always #5 clk = ~clk;
    logo_renderer dut (
        .clk(clk), .reset(reset), .x_next(12'd0), .line_start(1'b0),
        .line_end(1'b0), .y(12'd0), .y_next(12'd0), .v_active(12'd720),
        .logo_corner(1'b0), .logo_left(12'd0), .logo_top(12'd0),
        .logo_size(12'd600), .logo_on(), .logo_rgb()
    );

    task check_address;
        input [15:0] requested;
        reg [15:0] previous_data;
        begin
            @(negedge clk);
            previous_data = dut.rom_data;
            address = requested;
            #1;
            if (dut.rom_data !== previous_data)
                $fatal(1, "ROM changed before clock at address %0d", requested);
            @(posedge clk);
            #1;
            if (dut.rom_data !== expected[requested])
                $fatal(1, "ROM mismatch address=%0d actual=%h expected=%h reset=%b",
                       requested, dut.rom_data, expected[requested], reset);
        end
    endtask

    initial begin
        $readmemh("logo.mem", expected);
        force dut.rom_address = address;
        for (i = 0; i < LOGO_ROM_WORDS; i = i + 1)
            check_address(i);
        for (i = 0; i < 4096; i = i + 1) begin
            random_state = {random_state[30:0], random_state[31] ^ random_state[21] ^ random_state[1] ^ random_state[0]};
            check_address(random_state % LOGO_ROM_WORDS);
        end
        if (LOGO_ROM_WORDS > 16384) begin
            check_address(16'd16383);
            check_address(16'd16384);
        end
        if (LOGO_ROM_WORDS > 32768) begin
            repeat (20) begin
                check_address(16'd32767);
                check_address(16'd32768);
                check_address(LOGO_ROM_WORDS - 1);
                check_address(16'd0);
            end
            reset = 1;
            check_address(16'd32767);
            check_address(16'd32768);
        end else begin
            reset = 1;
            check_address(LOGO_ROM_WORDS - 1);
        end
        reset = 0;
        check_address(LOGO_ROM_WORDS - 1);
        check_address(16'd0);
        $display("PASS: %0d ROM words, random access, bank transitions and reset", LOGO_ROM_WORDS);
        $finish;
    end
endmodule
