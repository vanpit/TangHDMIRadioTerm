`timescale 1ns/1ps
`default_nettype none

module device_id_response_sim;
    localparam integer BIT_TICKS = 9;
    localparam [199:0] EXPECTED = {
        8'hA5, 8'h01, 8'h84, 8'h14, "TANG-HDMI-RADIO-TERM", 8'hD0
    };
    reg clk = 0;
    reg host_tx = 1;
    wire fpga_tx;
    wire [7:0] rx_data, response_data;
    wire rx_valid, response_valid, request;
    wire [127:0] callsign, frequency;
    wire [4:0] callsign_length, frequency_length;
    integer received = 0;

    always #5 clk = ~clk;

    uart_rx #(.CLK_HZ(27000000), .BAUD(3000000)) host_to_fpga (
        .clk(clk), .rx(host_tx), .data(rx_data), .data_valid(rx_valid)
    );
    callsign_protocol protocol (
        .clk(clk), .rx_data(rx_data), .rx_valid(rx_valid),
        .identify_request(request), .callsign(callsign),
        .callsign_length(callsign_length), .frequency(frequency),
        .frequency_length(frequency_length)
    );
    device_id_response #(.CLK_HZ(27000000), .BAUD(3000000)) response (
        .clk(clk), .request(request), .tx(fpga_tx)
    );
    uart_rx #(.CLK_HZ(27000000), .BAUD(3000000)) fpga_to_host (
        .clk(clk), .rx(fpga_tx), .data(response_data), .data_valid(response_valid)
    );

    always @(posedge clk) begin
        if (response_valid) begin
            if (received >= 50 ||
                response_data !== EXPECTED[199 - (received % 25) * 8 -: 8])
                $fatal(1, "Unexpected response byte %0d: %02x", received, response_data);
            received <= received + 1;
        end
    end

    task send_byte;
        input [7:0] value;
        integer bit_number;
        begin
            @(negedge clk);
            host_tx = 0;
            repeat (BIT_TICKS) @(negedge clk);
            for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1) begin
                host_tx = value[bit_number];
                repeat (BIT_TICKS) @(negedge clk);
            end
            host_tx = 1;
            repeat (BIT_TICKS) @(negedge clk);
        end
    endtask

    task valid_request;
        begin
            send_byte(8'hA5); send_byte(8'h01); send_byte(8'h04);
            send_byte(8'h00); send_byte(8'h3F);
        end
    endtask

    task await_count;
        input integer target;
        integer ticks;
        begin
            ticks = 0;
            while (received < target && ticks < 100000) begin
                @(negedge clk);
                ticks = ticks + 1;
            end
            if (received != target)
                $fatal(1, "Timed out: received %0d of %0d bytes", received, target);
            repeat (BIT_TICKS * 2) @(negedge clk);
        end
    endtask

    initial begin
        repeat (BIT_TICKS) @(negedge clk);
        if (fpga_tx !== 1'b1)
            $fatal(1, "TX is not idle high");

        // Bad CRC, unsupported version and nonzero length must not trigger replies.
        send_byte(8'hA5); send_byte(8'h01); send_byte(8'h04);
        send_byte(8'h00); send_byte(8'h3E);
        send_byte(8'hA5); send_byte(8'h02); send_byte(8'h04);
        send_byte(8'h00); send_byte(8'h82);
        send_byte(8'hA5); send_byte(8'h01); send_byte(8'h04);
        send_byte(8'h01); send_byte(8'h41); send_byte(8'h68);
        repeat (BIT_TICKS * 12) @(negedge clk);
        if (received != 0 || fpga_tx !== 1'b1)
            $fatal(1, "Invalid request produced a response");

        valid_request();
        valid_request(); // A request received during a response is ignored.
        await_count(25);
        repeat (BIT_TICKS * 12) @(negedge clk);
        if (received != 25 || callsign_length != 0 || frequency_length != 0)
            $fatal(1, "Busy request or identification changed state");

        valid_request();
        await_count(50);
        repeat (BIT_TICKS * 12) @(negedge clk);
        if (received != 50 || fpga_tx !== 1'b1)
            $fatal(1, "Unexpected extra response or TX not idle");
        $display("PASS: UART device identification, validation and busy handling");
        $finish;
    end
endmodule

`default_nettype wire
