`timescale 1ps/1ps
`default_nettype none

module uart_rx_sim;
    localparam integer CLK_HZ = 27000000;
    localparam integer BAUD = 3000000;
    localparam integer BIT_TICKS = CLK_HZ / BAUD;
    localparam integer BIT_PERIOD_PS = 333342;

    reg clk = 0;
    reg rx = 1;
    wire [7:0] data;
    wire data_valid;
    reg [7:0] expected [0:4095];
    integer expected_count = 0;
    integer received_count = 0;
    reg [31:0] random_state = 32'h5EED1234;

    always #18519 clk = ~clk;
    always @(posedge clk) begin
        if (data_valid) begin
            if (received_count >= expected_count)
                $fatal(1, "Unexpected UART byte %02x", data);
            if (data !== expected[received_count])
                $fatal(1, "UART byte %0d mismatch: got %02x expected %02x",
                    received_count, data, expected[received_count]);
            received_count = received_count + 1;
        end
    end

    uart_rx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) dut (
        .clk(clk), .rx(rx), .data(data), .data_valid(data_valid)
    );

    task queue_expected;
        input [7:0] value;
        begin
            expected[expected_count] = value;
            expected_count = expected_count + 1;
        end
    endtask

    task send_frame;
        input [7:0] value;
        input integer period_ps;
        integer bit_number;
        begin
            rx = 1'b0;
            #(period_ps);
            for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1) begin
                rx = value[bit_number];
                #(period_ps);
            end
            rx = 1'b1;
            #(period_ps);
        end
    endtask

    task send_frame_with_phase;
        input [7:0] value;
        input integer phase_ps;
        input integer period_ps;
        begin
            @(posedge clk);
            #(phase_ps);
            send_frame(value, period_ps);
        end
    endtask

    task send_bad_stop;
        input [7:0] value;
        integer bit_number;
        begin
            rx = 1'b0;
            #(BIT_PERIOD_PS);
            for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1) begin
                rx = value[bit_number];
                #(BIT_PERIOD_PS);
            end
            rx = 1'b0;
            #(BIT_PERIOD_PS);
            rx = 1'b1;
            #(BIT_PERIOD_PS);
        end
    endtask

    task wait_for_expected;
        integer timeout;
        begin
            timeout = 0;
            while (received_count < expected_count && timeout < 1000) begin
                @(posedge clk);
                timeout = timeout + 1;
            end
            repeat (BIT_TICKS * 2) @(posedge clk);
            if (received_count != expected_count)
                $fatal(1, "Received %0d of %0d expected bytes",
                    received_count, expected_count);
        end
    endtask

    integer value;
    integer phase;
    reg [7:0] random_byte;
    initial begin
        if (BIT_TICKS != 9)
            $fatal(1, "Test requires exactly 9 clock cycles per bit");

        queue_expected(8'hA5);
        send_frame_with_phase(8'hA5, 0, BIT_PERIOD_PS);

        for (value = 0; value < 256; value = value + 1) begin
            queue_expected(value[7:0]);
            send_frame(value[7:0], BIT_PERIOD_PS);
        end

        for (value = 0; value < 512; value = value + 1) begin
            random_state = random_state * 1664525 + 1013904223;
            random_byte = random_state[15:8];
            queue_expected(random_byte);
            send_frame(random_byte, BIT_PERIOD_PS);
        end

        for (value = 0; value < 10; value = value + 1) begin
            phase = value * 3703;
            queue_expected(value[7:0] ^ 8'hD3);
            send_frame_with_phase(value[7:0] ^ 8'hD3, phase, BIT_PERIOD_PS);
            rx = 1'b1;
            repeat (BIT_TICKS * 2) @(posedge clk);
        end

        for (value = 0; value < 24; value = value + 1) begin
            random_state = random_state * 1664525 + 1013904223;
            queue_expected(random_state[23:16]);
            send_frame(random_state[23:16], BIT_PERIOD_PS * 98 / 100);
        end
        for (value = 0; value < 24; value = value + 1) begin
            random_state = random_state * 1664525 + 1013904223;
            queue_expected(random_state[23:16]);
            send_frame(random_state[23:16], BIT_PERIOD_PS * 102 / 100);
        end

        value = received_count;
        send_bad_stop(8'h69);
        repeat (BIT_TICKS * 20) @(posedge clk);
        if (received_count != value)
            $fatal(1, "UART accepted a frame with a low stop bit");
        queue_expected(8'h96);
        send_frame(8'h96, BIT_PERIOD_PS);

        wait_for_expected();
        $display("PASS: UART 3 Mbaud 8N1, exhaustive bytes, continuous/random data, phase, baud tolerance and frame recovery");
        $finish;
    end
endmodule

`default_nettype wire
