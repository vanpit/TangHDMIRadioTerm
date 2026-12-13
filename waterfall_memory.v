`default_nettype none

// Memory-domain scheduler. Read requests take priority between byte writes.
module waterfall_memory #(
    parameter integer LINE_SAMPLES = 1152,
    parameter integer HISTORY_LINES = 72,
    parameter integer SLOT_BITS = 7
) (
    input wire clk, input wire reset,
    input wire frame_tick, input wire clear_request,
    input wire [31:0] range_id, input wire range_valid,
    input wire line_pending, input wire [31:0] line_range_id,
    output reg line_release = 0,
    output reg [10:0] stage_address = 0,
    input wire [7:0] stage_data,
    input wire read_request, input wire [SLOT_BITS-1:0] read_row,
    input wire read_bank,
    output wire read_ready,
    output reg read_done = 0, output reg read_has_data = 0,
    output reg buffer_write = 0, output reg buffer_bank = 0,
    output reg [8:0] buffer_address = 0,
    output reg [31:0] buffer_data = 0,
    output wire memory_valid, output wire memory_write,
    output wire [22:0] memory_address, output wire [7:0] memory_write_data,
    input wire memory_ready, input wire memory_done,
    input wire read_word_valid, input wire [31:0] read_word,
    input wire [22:0] read_word_address
);
    localparam integer BURSTS = LINE_SAMPLES / 32;
    localparam integer LINE_WORDS = LINE_SAMPLES / 4;
    localparam [2:0] IDLE = 0, READ_REQ = 1, READ_WAIT = 2,
                     WRITE_PREFETCH = 3, WRITE_CAPTURE = 4,
                     WRITE_REQ = 5, WRITE_WAIT = 6, READ_FINISH = 7;
    reg [2:0] state = IDLE;
    reg [22:0] read_base = 0, write_base = 0;
    reg [6:0] burst_index = 0;
    reg [8:0] word_index = 0;
    reg [10:0] write_index = 0;
    reg [7:0] write_value = 0;
    reg writing = 0, cancel_write = 0;
    reg pending_read = 0;
    wire [20:0] read_word_offset =
        read_word_address[22:2] - read_base[22:2];
    reg [SLOT_BITS-1:0] pending_row = 0;
    reg pending_bank = 0;
    reg history_start = 0, history_finished = 0;
    wire history_ready;
    wire [SLOT_BITS-1:0] write_slot, head, count;
    wire [SLOT_BITS:0] slot_unwrapped =
        pending_row > head ? head + HISTORY_LINES + 1 - pending_row :
                             head - pending_row;

    waterfall_history #(.HISTORY_LINES(HISTORY_LINES), .SLOT_BITS(SLOT_BITS))
    history (
        .clk(clk), .reset(reset), .frame_tick(frame_tick),
        .clear_request(clear_request), .line_start(history_start),
        .line_finished(history_finished), .line_ready(history_ready),
        .write_slot(write_slot), .head(head), .count(count)
    );

    assign read_ready = !pending_read && state != READ_REQ &&
                        state != READ_WAIT && state != READ_FINISH;
    assign memory_valid = state == READ_REQ || (state == WRITE_REQ && !cancel_write && !clear_request);
    assign memory_write = state == WRITE_REQ;
    assign memory_address = state == READ_REQ ?
        read_base + {11'b0, burst_index, 5'b0} : write_base + write_index;
    assign memory_write_data = write_value;

    always @(posedge clk) begin
        read_done <= 0;
        buffer_write <= 0;
        history_start <= 0;
        history_finished <= 0;
        if (reset) begin
            state <= IDLE;
            line_release <= 0;
            stage_address <= 0;
            read_has_data <= 0;
            buffer_bank <= 0;
            buffer_address <= 0;
            buffer_data <= 0;
            read_base <= 0;
            write_base <= 0;
            burst_index <= 0;
            word_index <= 0;
            write_index <= 0;
            write_value <= 0;
            writing <= 0;
            cancel_write <= 0;
            pending_read <= 0;
            pending_row <= 0;
            pending_bank <= 0;
        end else begin
            if (!line_pending)
                line_release <= 0;
            if (read_request && read_ready) begin
                pending_read <= 1;
                pending_row <= read_row;
                pending_bank <= read_bank;
            end
            if (clear_request && writing)
                cancel_write <= 1;
            case (state)
                IDLE: begin
                    if (pending_read) begin
                        pending_read <= 0;
                        if (pending_row >= count) begin
                            read_has_data <= 0;
                            read_done <= 1;
                        end else begin
                            read_base <= slot_unwrapped * LINE_SAMPLES;
                            burst_index <= 0;
                            word_index <= 0;
                            buffer_bank <= pending_bank;
                            state <= READ_REQ;
                        end
                    end else if (writing) begin
                        if (cancel_write || clear_request) begin
                            writing <= 0;
                            cancel_write <= 0;
                            history_finished <= 1;
                            line_release <= 1;
                        end else begin
                            stage_address <= write_index;
                            state <= WRITE_PREFETCH;
                        end
                    end else if (line_pending && !line_release && history_ready) begin
                        if (!range_valid || line_range_id != range_id) begin
                            line_release <= 1;
                        end else begin
                            history_start <= 1;
                            writing <= 1;
                            cancel_write <= 0;
                            write_index <= 0;
                            write_base <= (head == HISTORY_LINES ? 0 : head + 1'b1) * LINE_SAMPLES;
                            state <= WRITE_PREFETCH;
                            stage_address <= 0;
                        end
                    end
                end
                WRITE_PREFETCH: state <= WRITE_CAPTURE;
                WRITE_CAPTURE: begin
                    write_value <= stage_data;
                    state <= WRITE_REQ;
                end
                WRITE_REQ: begin
                    if (cancel_write || clear_request) begin
                        writing <= 0;
                        cancel_write <= 0;
                        history_finished <= 1;
                        line_release <= 1;
                        state <= IDLE;
                    end else if (memory_ready)
                        state <= WRITE_WAIT;
                end
                WRITE_WAIT: if (memory_done) begin
                    if (cancel_write || clear_request ||
                        write_index == LINE_SAMPLES - 1) begin
                        writing <= 0;
                        cancel_write <= 0;
                        history_finished <= 1;
                        line_release <= 1;
                    end else begin
                        write_index <= write_index + 1'b1;
                    end
                    state <= IDLE;
                end
                READ_REQ: if (memory_ready)
                    state <= READ_WAIT;
                READ_WAIT: begin
                    if (read_word_valid) begin
                        if (read_word_offset < LINE_WORDS) begin
                            buffer_write <= 1;
                            buffer_address <= read_word_offset[8:0];
                            buffer_data <= read_word;
                            word_index <= word_index + 1'b1;
                        end
                    end
                    if (memory_done) begin
                        if (burst_index == BURSTS - 1) begin
                            state <= READ_FINISH;
                        end else begin
                            burst_index <= burst_index + 1'b1;
                            state <= READ_REQ;
                        end
                    end
                end
                READ_FINISH: begin
                    read_has_data <= word_index == LINE_WORDS;
                    read_done <= 1;
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule

`default_nettype wire
