`default_nettype none

// Destructive power-on test; the manager remains responsible for refresh.
module sdram_selftest #(
    parameter integer ADDRESS_BITS = 23,
    parameter integer RETENTION_CYCLES = 1800000
) (
    input wire clk, input wire reset, input wire initialized,
    output wire valid, output wire write,
    output wire [22:0] address, output wire [7:0] write_data,
    input wire ready, input wire done, input wire [7:0] read_data,
    output reg started, output reg passed, output reg failed
);
    localparam [2:0] WAIT_INIT = 0, ISSUE = 1, WAIT_DONE = 2,
                     RETAIN = 3, FINISHED = 4;
    reg [2:0] state;
    reg [2:0] pattern;
    reg reading;
    reg [ADDRESS_BITS-1:0] index;
    reg [31:0] retention_count;
    wire [22:0] full_address = {{(23-ADDRESS_BITS){1'b0}}, index};
    assign address = full_address;
    assign valid = state == ISSUE;
    assign write = !reading;

    function [7:0] pattern_data;
        input [2:0] which;
        input [22:0] a;
        reg [31:0] mix;
        begin
            mix = {9'b0, a} ^ 32'h9e3779b9;
            mix = mix ^ (mix << 13);
            mix = mix ^ (mix >> 17);
            mix = mix ^ (mix << 5);
            case (which)
                0: pattern_data = 8'h00;
                1: pattern_data = 8'hff;
                2: pattern_data = 8'h55;
                3: pattern_data = 8'haa;
                4: pattern_data = a[7:0];
                5: pattern_data = a[15:8];
                6: pattern_data = {1'b0, a[22:16]};
                default: pattern_data = mix[7:0] ^ mix[15:8] ^ mix[23:16] ^ mix[31:24];
            endcase
        end
    endfunction
    assign write_data = pattern_data(pattern, full_address);

    always @(posedge clk) begin
        if (reset) begin
            state <= WAIT_INIT;
            pattern <= 0;
            reading <= 0;
            index <= 0;
            retention_count <= 0;
            started <= 0;
            passed <= 0;
            failed <= 0;
        end else begin
            case (state)
                WAIT_INIT: if (initialized) begin
                    started <= 1;
                    state <= ISSUE;
                end
                ISSUE: if (ready) state <= WAIT_DONE;
                WAIT_DONE: if (done) begin
                    if (reading && read_data != write_data) begin
                        failed <= 1;
                        state <= FINISHED;
                    end else if (&index) begin
                        index <= 0;
                        if (!reading) begin
                            reading <= 1;
                            if (pattern == 7) begin
                                retention_count <= 0;
                                state <= RETAIN;
                            end else state <= ISSUE;
                        end else if (pattern == 7) begin
                            passed <= 1;
                            state <= FINISHED;
                        end else begin
                            reading <= 0;
                            pattern <= pattern + 1'b1;
                            state <= ISSUE;
                        end
                    end else begin
                        index <= index + 1'b1;
                        state <= ISSUE;
                    end
                end
                RETAIN: if (retention_count == RETENTION_CYCLES - 1)
                    state <= ISSUE;
                else retention_count <= retention_count + 1'b1;
                default: state <= FINISHED;
            endcase
        end
    end
endmodule

`default_nettype wire
