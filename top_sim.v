`timescale 1ns/1ps
`default_nettype none

module top_sim;
    reg clk = 0;
    wire uart_tx, uart_led_n, tmds_clk_p, tmds_clk_n;
    wire [2:0] tmds_d_p, tmds_d_n;
    reg [11:0] test_x, test_y;
    reg uart_rx = 1;

    always #5 clk = ~clk;

    top dut (
        .clk(clk), .uart_rx(uart_rx), .uart_tx(uart_tx),
        .uart_led_n(uart_led_n), .tmds_clk_p(tmds_clk_p),
        .tmds_clk_n(tmds_clk_n), .tmds_d_p(tmds_d_p),
        .tmds_d_n(tmds_d_n)
    );

    task check_pixel;
        input [11:0] px;
        input [11:0] py;
        input expected_active, expected_hs, expected_vs;
        begin
            @(negedge clk);
            test_x = px;
            test_y = py;
            force dut.picture.timing.x = test_x;
            force dut.picture.timing.y = test_y;
            repeat (16) @(posedge clk);
            #1;
            if (dut.active !== expected_active ||
                dut.hs !== expected_hs || dut.vs !== expected_vs)
                $fatal(1, "Incorrect 720p timing at (%0d,%0d): active=%b hs=%b vs=%b",
                       px, py, dut.active, dut.hs, dut.vs);
            release dut.picture.timing.x;
            release dut.picture.timing.y;
        end
    endtask

    task send_uart_byte;
        input [7:0] value;
        integer bit_index;
        begin
            @(negedge clk);
            uart_rx = 0;
            repeat (9) @(negedge clk);
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                uart_rx = value[bit_index];
                repeat (9) @(negedge clk);
            end
            uart_rx = 1;
            repeat (9) @(negedge clk);
        end
    endtask

    task check_memory_to_clk_crossing;
        begin
            wait (!dut.memory_reset);
            force dut.waterfall_line_release = 1'b1;
            force dut.waterfall_memory_ack = 1'b1;
            @(negedge clk);
            #1;
            if (dut.waterfall_release_negedge !== 1'b1 ||
                dut.waterfall_memory_ack_negedge !== 1'b1)
                $fatal(1, "Memory-to-clk signals were not captured on the falling edge");
            @(posedge clk);
            #1;
            if (dut.waterfall_release_meta !== 1'b1 ||
                dut.waterfall_config.memory_ack_meta !== 1'b1)
                $fatal(1, "Falling-edge captures did not reach the first clk synchronizer stage");
            release dut.waterfall_line_release;
            release dut.waterfall_memory_ack;
        end
    endtask

    initial begin
        if (dut.pll.IDIV_SEL != 3 || dut.pll.FBDIV_SEL != 54 ||
            dut.pll.ODIV_SEL != 2 || dut.divider.DIV_MODE != "5")
            $fatal(1, "Incorrect PLL settings for 74.25 MHz pixel clock");
        if (dut.picture.h_total != 1650 || dut.picture.v_total != 750)
            $fatal(1, "Incorrect 720p frame totals");
        check_pixel(1279, 719, 1, 0, 0);
        check_pixel(1280, 719, 0, 0, 0);
        check_pixel(0, 720, 0, 0, 0);
        check_pixel(1389, 0, 0, 0, 0);
        check_pixel(1390, 0, 0, 1, 0);
        check_pixel(1429, 0, 0, 1, 0);
        check_pixel(1430, 0, 0, 0, 0);
        check_pixel(0, 724, 0, 0, 0);
        check_pixel(0, 725, 0, 0, 1);
        check_pixel(0, 729, 0, 0, 1);
        check_pixel(0, 730, 0, 0, 0);
        check_memory_to_clk_crossing();
        @(negedge clk);
        dut.picture.timing.x = 12'd1649;
        dut.picture.timing.y = 12'd749;
        @(posedge clk);
        #1;
        if (dut.picture.timing.x != 0 || dut.picture.timing.y != 0)
            $fatal(1, "720p frame counters did not wrap");
        force dut.memory_locked = 0;
        repeat (5) @(negedge clk);
        if (!dut.memory_reset || dut.pixel_reset)
            $fatal(1, "Memory PLL failure must not reset video");
        check_pixel(1390, 0, 0, 1, 0);
        send_uart_byte(8'ha5);
        send_uart_byte(8'h01);
        send_uart_byte(8'h01);
        send_uart_byte(8'h01);
        send_uart_byte(8'h41);
        send_uart_byte(8'ha8);
        repeat (10) @(negedge clk);
        if (dut.callsign_length != 1 || dut.callsign[127:120] != "A")
            $fatal(1, "Memory PLL failure blocked UART callsign command");
        release dut.memory_locked;
        repeat (5) @(negedge clk);
        if (dut.memory_reset)
            $fatal(1, "Memory reset did not release after PLL recovery");
        $display("PASS: fixed 720p clock configuration and timing boundaries");
        $display("PASS: memory PLL failure does not block video timing or UART");
        $finish;
    end
endmodule

module rPLL #(
    parameter FCLKIN = "", IDIV_SEL = 0, FBDIV_SEL = 0, ODIV_SEL = 0,
    parameter DEVICE = "", PSDA_SEL = "", DUTYDA_SEL = ""
) (
    input wire CLKIN, RESET, RESET_P, CLKFB,
    input wire [5:0] FBDSEL, IDSEL, ODSEL,
    input wire [3:0] PSDA, DUTYDA, FDLY,
    output wire CLKOUT, CLKOUTP, LOCK
);
    assign CLKOUT = CLKIN;
    assign CLKOUTP = ~CLKIN;
    assign LOCK = 1'b1;
endmodule

module CLKDIV #(parameter DIV_MODE = "", GSREN = "") (
    input wire HCLKIN, RESETN, CALIB,
    output wire CLKOUT
);
    assign CLKOUT = HCLKIN;
endmodule

module OSER10 (
    input wire PCLK, FCLK, RESET,
    input wire D0, D1, D2, D3, D4, D5, D6, D7, D8, D9,
    output wire Q
);
    assign Q = D0;
endmodule

module TLVDS_OBUF (input wire I, output wire O, OB);
    assign O = I;
    assign OB = ~I;
endmodule

`default_nettype wire
