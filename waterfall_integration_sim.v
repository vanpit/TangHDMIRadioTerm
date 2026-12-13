`timescale 1ns/1ps
`default_nettype none
module waterfall_integration_sim;
    reg clk = 0, rx_valid = 0;
    reg [7:0] rx_data = 0;
    reg [11:0] forced_x = 1, forced_y = 0;
    wire [31:0] dq;
    wire [10:0] a;
    wire [1:0] ba;
    wire cs, we, ras, cas, sdram_clk, cke;
    wire [3:0] dqm;
    reg [31:0] memory [0:4095], dq_out;
    reg dq_enable = 0;
    reg [10:0] row;
    reg [7:0] column, payload [0:54], raw [0:1165], encoded [0:1172];
    reg [2:0] read_delay = 0;
    reg [3:0] remaining = 0;
    reg [7:0] crc8;
    reg [15:0] crc16;
    integer i, n, code_position, code, encoded_length;
    always #5 clk = ~clk;
    assign dq = dq_enable ? dq_out : 32'bz;
    top dut (
        .clk(clk), .uart_rx(1'b1), .IO_sdram_dq(dq),
        .O_sdram_addr(a), .O_sdram_ba(ba), .O_sdram_cs_n(cs),
        .O_sdram_wen_n(we), .O_sdram_ras_n(ras), .O_sdram_cas_n(cas),
        .O_sdram_clk(sdram_clk), .O_sdram_cke(cke), .O_sdram_dqm(dqm)
    );
    always @(posedge sdram_clk) begin
        if (read_delay != 0) begin
            read_delay <= read_delay - 1'b1;
            if (read_delay == 1) begin
                dq_out <= memory[{row[3:0], column}];
                dq_enable <= 1; column <= column + 1'b1; remaining <= 7;
            end
        end else if (remaining != 0) begin
            dq_out <= memory[{row[3:0], column}];
            column <= column + 1'b1; remaining <= remaining - 1'b1;
        end else dq_enable <= 0;
        if (!cs && cke) case ({ras, cas, we})
            3'b011: row <= a;
            3'b100: for (i = 0; i < 4; i = i + 1)
                if (!dqm[i]) memory[{row[3:0], a[7:0]}][i*8 +: 8] <= dq[i*8 +: 8];
            // Explicit earlier-DQ hypothesis; not an independent SDRAM model.
            3'b101: begin column <= a[7:0]; read_delay <= 1; end
            default: ;
        endcase
    end
    function [7:0] crc8_byte;
        input [7:0] current, value;
        reg [7:0] work;
        integer b;
        begin
            work = current ^ value;
            for (b = 0; b < 8; b = b + 1)
                work = work[7] ? (work << 1) ^ 8'h07 : work << 1;
            crc8_byte = work;
        end
    endfunction
    function [15:0] crc16_byte;
        input [15:0] current;
        input [7:0] value;
        reg [15:0] work;
        integer b;
        begin
            work = current ^ {value, 8'h00};
            for (b = 0; b < 8; b = b + 1)
                work = work[15] ? (work << 1) ^ 16'h1021 : work << 1;
            crc16_byte = work;
        end
    endfunction
    task send_byte;
        input [7:0] value;
        begin
            @(negedge clk); rx_data = value; rx_valid = 1;
            @(negedge clk); rx_valid = 0;
            repeat (88) @(negedge clk);
        end
    endtask
    task send_command;
        input [7:0] command, size;
        begin
            crc8 = crc8_byte(crc8_byte(crc8_byte(0, 1), command), size);
            send_byte(8'ha5); send_byte(1); send_byte(command); send_byte(size);
            for (n = 0; n < size; n = n + 1) begin
                crc8 = crc8_byte(crc8, payload[n]);
                send_byte(payload[n]);
            end
            send_byte(crc8);
        end
    endtask
    task frame_start;
        begin
            @(negedge clk); forced_y = 720; forced_x = 0;
            @(negedge clk); forced_x = 1;
        end
    endtask
    task make_line;
        input reg bad;
        input [7:0] range;
        begin
            raw[0] = 1; raw[1] = 8'h11; raw[2] = 8'h86; raw[3] = 4;
            raw[4] = 1; raw[5] = 0;
            raw[6] = range; raw[7] = 0; raw[8] = 0; raw[9] = 0;
            raw[10] = 8'h80; raw[11] = 4;
            for (n = 0; n < 1152; n = n + 1) raw[12+n] = n;
            crc16 = 16'hffff;
            for (n = 0; n < 1164; n = n + 1) crc16 = crc16_byte(crc16, raw[n]);
            if (bad) crc16 = crc16 ^ 1;
            raw[1164] = crc16[7:0]; raw[1165] = crc16[15:8];
            code_position = 0; encoded_length = 1; code = 1;
            for (n = 0; n < 1166; n = n + 1) begin
                if (raw[n] == 0) begin
                    encoded[code_position] = code; code_position = encoded_length;
                    encoded_length = encoded_length + 1; code = 1;
                end else begin
                    encoded[encoded_length] = raw[n]; encoded_length = encoded_length + 1;
                    code = code + 1;
                    if (code == 255) begin
                        encoded[code_position] = code; code_position = encoded_length;
                        encoded_length = encoded_length + 1; code = 1;
                    end
                end
            end
            encoded[code_position] = code;
        end
    endtask
    task send_line;
        begin
            send_byte(0);
            for (n = 0; n < encoded_length; n = n + 1) send_byte(encoded[n]);
            send_byte(0);
        end
    endtask
    initial begin
        force dut.received_byte = rx_data;
        force dut.received_valid = rx_valid;
        force dut.picture.timing.x = forced_x;
        force dut.picture.timing.y = forced_y;
        wait(dut.memory_initialized);
        repeat (20) @(negedge clk);
        payload[0] = "A";
        send_command(1, 1);
        for (n = 0; n < 55; n = n + 1) payload[n] = 8'h20;
        payload[0] = 1; payload[1] = 0; payload[2] = 0; payload[3] = 0;
        payload[4] = 1; payload[5] = "1";
        payload[21] = 1; payload[22] = "2";
        payload[38] = 1; payload[39] = "3";
        send_command(8'h12, 55);
        wait(dut.waterfall_config_toggle == 1);
        frame_start();
        wait(dut.waterfall_memory_ack == 1);
        wait(dut.waterfall_config_ack == 1);
        payload[0] = 1;
        send_command(8'h10, 1);
        wait(dut.waterfall_config_toggle == 0);
        wait(dut.waterfall_memory_ack == 0);
        wait(dut.waterfall_config_ack == 0);
        if (!dut.picture.waterfall_mode_pixel || !dut.picture.normal_mode_sync)
            $fatal(1, "Waterfall mode or callsign did not commit");
        make_line(0, 1);
        send_line();
        wait(dut.waterfall_line_release);
        wait(!dut.waterfall_line_pending);
        repeat (10) @(negedge clk);
        if (dut.waterfall_memory_path.scheduler.history.count != 0)
            $fatal(1, "History moved before frame boundary");
        frame_start();
        repeat (10) @(negedge clk);
        if (dut.waterfall_memory_path.scheduler.history.count != 1)
            $fatal(1, "Valid line was not published");
        @(negedge clk); forced_y = 583; forced_x = 0;
        @(negedge clk); forced_x = 1;
        wait(dut.waterfall_read_toggle == dut.waterfall_read_ack);
        repeat (10) @(negedge clk);
        @(negedge clk); forced_y = 584; forced_x = 0;
        @(negedge clk); forced_x = 1;
        if (!dut.picture.waterfall.display_valid)
            $fatal(1, "Prefetched line was not displayed");
        if (dut.waterfall_buffer_data !== 32'h7f7e7d7c ||
            dut.waterfall_buffer_address !== 287)
            $fatal(1, "Incorrect last prefetched word");
        @(negedge clk); forced_x = 63;
        repeat (20) @(negedge clk);
        if (dut.rgb !== 24'h000010)
            $fatal(1, "First waterfall pixel incorrect: %h", dut.rgb);
        make_line(1, 1);
        send_line();
        frame_start();
        repeat (10) @(negedge clk);
        if (dut.waterfall_memory_path.scheduler.history.count != 1)
            $fatal(1, "Bad CRC changed history");
        for (n = 0; n < 55; n = n + 1) payload[n] = 8'h20;
        payload[0] = 2; payload[1] = 0; payload[2] = 0; payload[3] = 0;
        payload[4] = 1; payload[5] = "4";
        payload[21] = 1; payload[22] = "5";
        payload[38] = 1; payload[39] = "6";
        send_command(8'h12, 55);
        wait(dut.waterfall_config_toggle == 1);
        if (dut.waterfall_memory_ack == 1 ||
            dut.waterfall_memory_path.scheduler.history.count != 1)
            $fatal(1, "RF change committed before frame boundary");
        make_line(0, 1);
        send_line();
        frame_start();
        wait(dut.waterfall_memory_ack == 1);
        wait(dut.waterfall_config_ack == 1);
        repeat (20) @(negedge clk);
        if (dut.waterfall_memory_path.scheduler.history.count != 0)
            $fatal(1, "RF change did not clear old history");
        wait(!dut.waterfall_line_pending);
        make_line(0, 2);
        send_line();
        wait(dut.waterfall_line_release);
        wait(!dut.waterfall_line_pending);
        repeat (10) @(negedge clk);
        frame_start();
        repeat (10) @(negedge clk);
        if (dut.waterfall_memory_path.scheduler.history.count != 1)
            $fatal(1, "New-range line not published");
        payload[0] = 0;
        send_command(8'h10, 1);
        wait(dut.waterfall_config_toggle == 0);
        wait(dut.waterfall_config_ack == 0);
        if (dut.picture.waterfall_mode_pixel ||
            dut.waterfall_memory_path.scheduler.history.count != 1)
            $fatal(1, "Audio switch lost history");
        send_command(8'h13, 0);
        wait(dut.waterfall_config_toggle == 1);
        if (dut.waterfall_memory_path.scheduler.history.count != 1)
            $fatal(1, "Explicit clear changed history before VBlank");
        frame_start();
        wait(dut.waterfall_memory_ack == 1);
        repeat (10) @(negedge clk);
        if (dut.waterfall_memory_path.scheduler.history.count != 0)
            $fatal(1, "Explicit clear did not clear history");
        $display("PASS: UART-to-SDRAM waterfall publication and HDMI prefetch");
        $finish;
    end
    initial begin #20000000; $fatal(1, "Integration timeout"); end
endmodule
`default_nettype wire
