`timescale 1ns/1ps
`default_nettype none

module waterfall_protocol_sim;
    reg clk = 0, reset = 1, rx_valid = 0, line_release = 0;
    reg [7:0] rx_data = 0;
    wire line_pending, sample_write;
    wire [15:0] line_sequence;
    wire [31:0] line_range_id;
    wire [10:0] sample_address;
    wire [7:0] sample_data;
    reg [7:0] staged [0:1151];
    reg [7:0] raw [0:1165];
    reg [7:0] encoded [0:1172];
    integer i, n, code_position, code, encoded_length, write_count = 0;
    reg [15:0] checksum;
    always #5 clk = ~clk;

    waterfall_protocol #(.CLK_HZ(1000)) dut (
        .clk(clk), .reset(reset), .rx_data(rx_data), .rx_valid(rx_valid),
        .line_release(line_release), .line_pending(line_pending),
        .line_sequence(line_sequence), .line_range_id(line_range_id),
        .sample_write(sample_write), .sample_address(sample_address),
        .sample_data(sample_data)
    );

    always @(posedge clk) if (sample_write) begin
        if (sample_address >= 1152) $fatal(1, "Sample address out of range");
        staged[sample_address] <= sample_data;
        write_count <= write_count + 1;
    end

    function [15:0] crc_byte;
        input [15:0] current;
        input [7:0] value;
        reg [15:0] work;
        integer bit_number;
        begin
            work = current ^ {value, 8'h00};
            for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1)
                work = work[15] ? (work << 1) ^ 16'h1021 : work << 1;
            crc_byte = work;
        end
    endfunction

    task send_byte;
        input [7:0] value;
        begin
            @(negedge clk);
            rx_data = value;
            rx_valid = 1;
            @(negedge clk);
            rx_valid = 0;
        end
    endtask

    task make_packet;
        input reg bad_crc;
        input reg bad_count;
        begin
            raw[0] = 1; raw[1] = 8'h11;
            raw[2] = 8'h86; raw[3] = 8'h04;
            raw[4] = 8'h34; raw[5] = 8'h12;
            raw[6] = 8'h78; raw[7] = 8'h56; raw[8] = 8'h34; raw[9] = 8'h12;
            raw[10] = bad_count ? 8'h7f : 8'h80; raw[11] = 8'h04;
            for (i = 0; i < 1152; i = i + 1) raw[12+i] = (i * 17) & 255;
            checksum = 16'hffff;
            for (i = 0; i < 1164; i = i + 1)
                checksum = crc_byte(checksum, raw[i]);
            if (bad_crc) checksum = checksum ^ 16'h0001;
            raw[1164] = checksum[7:0];
            raw[1165] = checksum[15:8];
            code_position = 0;
            encoded_length = 1;
            code = 1;
            for (i = 0; i < 1166; i = i + 1) begin
                if (raw[i] == 0) begin
                    encoded[code_position] = code;
                    code_position = encoded_length;
                    encoded_length = encoded_length + 1;
                    code = 1;
                end else begin
                    encoded[encoded_length] = raw[i];
                    encoded_length = encoded_length + 1;
                    code = code + 1;
                    if (code == 255) begin
                        encoded[code_position] = code;
                        code_position = encoded_length;
                        encoded_length = encoded_length + 1;
                        code = 1;
                    end
                end
            end
            encoded[code_position] = code;
        end
    endtask

    task send_packet;
        input integer count;
        begin
            send_byte(0);
            for (n = 0; n < count; n = n + 1) send_byte(encoded[n]);
            send_byte(0);
            repeat (3) @(negedge clk);
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        reset = 0;
        send_byte(8'ha5); send_byte(1); send_byte(6); send_byte(3);
        send_byte(0); send_byte(1); send_byte(2); send_byte(0);
        if (dut.binary_mode) $fatal(1, "Zero in ASCII payload started COBS");
        make_packet(0, 0);
        send_packet(encoded_length);
        if (!line_pending || line_sequence != 16'h1234 ||
            line_range_id != 32'h12345678 || write_count != 1152)
            $fatal(1, "Valid line was not published");
        for (i = 0; i < 1152; i = i + 1)
            if (staged[i] !== ((i * 17) & 255))
                $fatal(1, "Sample %0d mismatch", i);
        send_packet(encoded_length);
        if (write_count != 1152 || !line_pending)
            $fatal(1, "Pending line buffer was overwritten");
        @(negedge clk); line_release = 1;
        @(negedge clk); line_release = 0;
        make_packet(1, 0);
        send_packet(encoded_length);
        if (line_pending) $fatal(1, "Bad CRC accepted");
        make_packet(0, 1);
        send_packet(encoded_length);
        if (line_pending) $fatal(1, "Bad sample count accepted");
        make_packet(0, 0);
        send_packet(40);
        if (line_pending) $fatal(1, "Truncated line accepted");
        send_byte(0); send_byte(3); send_byte(1);
        repeat (110) @(negedge clk);
        send_packet(encoded_length);
        if (!line_pending) $fatal(1, "Timeout did not recover parser");
        $display("PASS: waterfall COBS, CRC, full-width staging and invalid frames");
        $finish;
    end
endmodule

`default_nettype wire
