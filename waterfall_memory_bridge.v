`default_nettype none

// Bundled CDC payloads remain stable until their matching toggle/level ACK.
module waterfall_memory_bridge (
    input wire clk, input wire reset, input wire initialized,
    input wire config_toggle, input wire [31:0] config_range_id,
    input wire config_range_valid, input wire [15:0] config_clear_revision,
    output reg config_ack = 0,
    input wire frame_toggle,
    input wire read_toggle, input wire [6:0] read_row, input wire read_bank,
    output reg read_ack = 0, output reg read_has_data = 0,
    input wire line_pending, input wire [31:0] line_range_id,
    output wire line_release,
    output wire [10:0] stage_address, input wire [7:0] stage_data,
    output wire buffer_write, output wire buffer_bank,
    output wire [8:0] buffer_address, output wire [31:0] buffer_data,
    output wire memory_valid, output wire memory_write,
    output wire [22:0] memory_address, output wire [7:0] memory_write_data,
    input wire memory_ready, input wire memory_done,
    input wire read_word_valid, input wire [31:0] read_word,
    input wire [22:0] read_word_address
);
    reg cfg_meta = 0, cfg_sync = 0, cfg_seen = 0, cfg_valid = 0;
    reg frame_meta = 0, frame_sync = 0, frame_seen = 0;
    reg read_meta = 0, read_sync = 0, read_seen = 0;
    reg line_meta = 0, line_sync = 0;
    reg [31:0] active_range_id = 0;
    reg active_range_valid = 0;
    reg [15:0] active_clear_revision = 0;
    reg waiting_clear = 0, clear_pulse = 0;
    reg request = 0, request_bank = 0, request_inflight = 0;
    reg [6:0] request_row = 0;
    wire scheduler_ready, scheduler_done, scheduler_has_data;
    wire frame_tick = initialized && frame_sync != frame_seen;

    waterfall_memory scheduler (
        .clk(clk), .reset(reset || !initialized), .frame_tick(frame_tick),
        .clear_request(clear_pulse), .range_id(active_range_id),
        .range_valid(active_range_valid),
        .line_pending(line_sync), .line_range_id(line_range_id),
        .line_release(line_release), .stage_address(stage_address), .stage_data(stage_data),
        .read_request(request), .read_row(request_row), .read_bank(request_bank),
        .read_ready(scheduler_ready), .read_done(scheduler_done),
        .read_has_data(scheduler_has_data),
        .buffer_write(buffer_write), .buffer_bank(buffer_bank),
        .buffer_address(buffer_address), .buffer_data(buffer_data),
        .memory_valid(memory_valid), .memory_write(memory_write),
        .memory_address(memory_address), .memory_write_data(memory_write_data),
        .memory_ready(memory_ready), .memory_done(memory_done),
        .read_word_valid(read_word_valid), .read_word(read_word),
        .read_word_address(read_word_address)
    );

    always @(posedge clk) begin
        cfg_meta <= config_toggle; cfg_sync <= cfg_meta;
        frame_meta <= frame_toggle; frame_sync <= frame_meta;
        read_meta <= read_toggle; read_sync <= read_meta;
        line_meta <= line_pending; line_sync <= line_meta;
        clear_pulse <= 0;
        request <= 0;
        if (reset) begin
            cfg_meta <= 0; cfg_sync <= 0; cfg_seen <= 0; cfg_valid <= 0;
            frame_meta <= 0; frame_sync <= 0; frame_seen <= 0;
            read_meta <= 0; read_sync <= 0; read_seen <= 0;
            line_meta <= 0; line_sync <= 0;
            active_range_id <= 0; active_range_valid <= 0;
            active_clear_revision <= 0;
            waiting_clear <= 0; clear_pulse <= 0; config_ack <= 0;
            request <= 0; request_bank <= 0; request_row <= 0;
            request_inflight <= 0; read_ack <= 0; read_has_data <= 0;
        end else if (!initialized) begin
            cfg_valid <= 0;
            config_ack <= !cfg_sync;
            frame_seen <= frame_sync;
            read_seen <= read_sync;
            read_ack <= read_sync;
            request_inflight <= 0;
            waiting_clear <= 0;
        end else begin
            if (frame_tick) frame_seen <= frame_sync;
            if ((!cfg_valid || cfg_sync != cfg_seen) && !waiting_clear) begin
                cfg_valid <= 1;
                cfg_seen <= cfg_sync;
                active_range_id <= config_range_id;
                active_range_valid <= config_range_valid;
                active_clear_revision <= config_clear_revision;
                if (config_range_valid != active_range_valid ||
                    config_range_id != active_range_id ||
                    config_clear_revision != active_clear_revision) begin
                    clear_pulse <= 1;
                    waiting_clear <= 1;
                end else config_ack <= cfg_sync;
            end else if (waiting_clear && frame_tick) begin
                waiting_clear <= 0;
                config_ack <= cfg_seen;
            end
            if (!request_inflight && read_sync != read_seen && scheduler_ready) begin
                read_seen <= read_sync;
                request_row <= read_row;
                request_bank <= read_bank;
                request <= 1;
                request_inflight <= 1;
            end
            if (request_inflight && scheduler_done) begin
                read_has_data <= scheduler_has_data;
                read_ack <= read_seen;
                request_inflight <= 0;
            end
        end
    end
endmodule

`default_nettype wire
