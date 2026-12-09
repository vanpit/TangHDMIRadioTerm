`default_nettype none

// Metadata for an N-line history plus one spare slot. All inputs are in clk.
// The writer must finish or abort its current slot before issuing another.
module waterfall_history #(
    parameter integer HISTORY_LINES = 72,
    parameter integer SLOT_BITS = 7
) (
    input wire clk,
    input wire reset,
    input wire frame_tick,
    input wire clear_request,
    input wire line_start,
    input wire line_finished,
    output wire line_ready,
    output reg [SLOT_BITS-1:0] write_slot = 0,
    output reg [SLOT_BITS-1:0] head = HISTORY_LINES,
    output reg [SLOT_BITS-1:0] count = 0
);
    reg writing = 0;
    reg cancelled = 0;
    reg pending = 0;
    reg clear_pending = 0;
    reg [SLOT_BITS-1:0] pending_slot = 0;

    assign line_ready = !reset && !writing && !pending &&
                        !clear_pending && !clear_request;

    always @(posedge clk) begin
        if (reset) begin
            writing <= 0;
            cancelled <= 0;
            pending <= 0;
            clear_pending <= 0;
            write_slot <= 0;
            pending_slot <= 0;
            head <= HISTORY_LINES;
            count <= 0;
        end else begin
            if (line_start && line_ready) begin
                write_slot <= head == HISTORY_LINES ? 0 : head + 1'b1;
                writing <= 1;
                cancelled <= 0;
            end
            if (line_finished && writing) begin
                writing <= 0;
                if (!cancelled && !clear_request && !clear_pending) begin
                    pending_slot <= write_slot;
                    pending <= 1;
                end
                cancelled <= 0;
            end
            if (clear_request) begin
                clear_pending <= 1;
                pending <= 0;
                if (writing && !line_finished)
                    cancelled <= 1;
            end
            if (frame_tick) begin
                if (clear_request || clear_pending) begin
                    head <= HISTORY_LINES;
                    count <= 0;
                    pending <= 0;
                    clear_pending <= 0;
                end else if (pending) begin
                    head <= pending_slot;
                    if (count < HISTORY_LINES)
                        count <= count + 1'b1;
                    pending <= 0;
                end
            end
        end
    end
endmodule

`default_nettype wire
