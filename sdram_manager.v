`default_nettype none

// All client signals are synchronous to clk. A request is accepted when
// valid && ready; exactly one done pulse follows, including for writes.
// With READ_BURST_8, read addresses must be 32-byte aligned and each read
// produces eight consecutive read_word_valid beats, least-addressed first.
module sdram_manager #(
    parameter integer CLOCK_HZ = 27000000,
    parameter integer REFRESH_CYCLES = 200,
    parameter integer READ_BURST_8 = 0
) (
    input wire clk, input wire clk_sdram, input wire reset,
    input wire valid, input wire write,
    input wire [22:0] address, input wire [7:0] write_data,
    output wire ready, output reg done, output reg [7:0] read_data,
    output reg read_word_valid, output reg [31:0] read_word,
    output reg [22:0] read_word_address,
    output reg initialized,
    inout wire [31:0] SDRAM_DQ,
    output wire [10:0] SDRAM_A, output wire [1:0] SDRAM_BA,
    output wire SDRAM_nCS, SDRAM_nWE, SDRAM_nRAS, SDRAM_nCAS,
    output wire SDRAM_CLK, SDRAM_CKE, output wire [3:0] SDRAM_DQM
);
    reg [15:0] refresh_count;
    reg active;
    wire busy;
    wire [7:0] controller_data;
    wire [31:0] controller_word;
    wire controller_data_ready;
    localparam [3:0] READ_WORD_LIMIT = READ_BURST_8 ? 4'd8 : 4'd1;
    reg [3:0] read_word_count;
    reg [22:0] read_base_address;
    wire refresh_due = refresh_count >= REFRESH_CYCLES;
    wire refresh = initialized && !busy && !active && refresh_due;
    assign ready = initialized && !busy && !active && !refresh_due;
    wire accept = valid && ready;

    sdram #(.FREQ(CLOCK_HZ), .READ_BURST_8(READ_BURST_8)) controller (
        .clk(clk), .clk_sdram(clk_sdram), .resetn(!reset),
        .rd(accept && !write), .wr(accept && write), .refresh(refresh),
        .addr(address), .din(write_data), .dout(controller_data),
        .dout32(controller_word), .data_ready(controller_data_ready), .busy(busy),
        .SDRAM_DQ(SDRAM_DQ), .SDRAM_A(SDRAM_A), .SDRAM_BA(SDRAM_BA),
        .SDRAM_nCS(SDRAM_nCS), .SDRAM_nWE(SDRAM_nWE),
        .SDRAM_nRAS(SDRAM_nRAS), .SDRAM_nCAS(SDRAM_nCAS),
        .SDRAM_CLK(SDRAM_CLK), .SDRAM_CKE(SDRAM_CKE), .SDRAM_DQM(SDRAM_DQM)
    );

    always @(posedge clk) begin
        if (reset) begin
            refresh_count <= 0;
            initialized <= 0;
            active <= 0;
            done <= 0;
            read_data <= 0;
            read_word_valid <= 0;
            read_word <= 0;
            read_word_address <= 0;
            read_word_count <= 0;
            read_base_address <= 0;
        end else begin
            done <= 0;
            read_word_valid <= 0;
            if (accept && !write) begin
                read_base_address <= address;
                read_word_count <= 0;
            end
            if (controller_data_ready && read_word_count < READ_WORD_LIMIT) begin
                read_word_valid <= 1;
                read_word <= controller_word;
                read_word_address <= read_base_address +
                    {18'b0, read_word_count[2:0], 2'b0};
                read_word_count <= read_word_count + 1'b1;
            end
            if (!initialized && !busy)
                initialized <= 1;
            if (!initialized || refresh)
                refresh_count <= 0;
            else if (refresh_count != 16'hffff)
                refresh_count <= refresh_count + 1'b1;
            if (accept)
                active <= 1;
            else if (active && !busy) begin
                active <= 0;
                read_data <= controller_data;
                done <= 1;
            end
        end
    end
endmodule

`default_nettype wire
