`default_nettype none

// Pixel-domain line prefetch handshake. Requests stay stable until acknowledged.
module waterfall_pixel_fetch (
    input wire clk, input wire reset,
    input wire line_start, input wire [11:0] y, input wire [11:0] v_active,
    input wire [11:0] top, bottom,
    input wire enable, input wire memory_online,
    output reg frame_toggle = 0,
    output reg request_toggle = 0,
    output reg [6:0] request_row = 0,
    output reg request_bank = 0,
    input wire ack_toggle, input wire ack_has_data,
    output reg display_bank = 0, output reg display_valid = 0
);
    reg ack_meta = 0, ack_sync = 0;
    reg has_meta = 0, has_sync = 0;
    reg busy = 0, completed = 0, completed_has_data = 0;
    reg [6:0] completed_row = 0;
    reg completed_bank = 0;
    wire [11:0] row = y - top;
    wire arrived = busy && ack_sync == request_toggle;

    always @(posedge clk) begin
        ack_meta <= ack_toggle;
        ack_sync <= ack_meta;
        has_meta <= ack_has_data;
        has_sync <= has_meta;
        if (reset) begin
            ack_meta <= 0; ack_sync <= 0; has_meta <= 0; has_sync <= 0;
            frame_toggle <= 0;
            request_toggle <= 0;
            request_row <= 0; request_bank <= 0;
            display_bank <= 0; display_valid <= 0;
            busy <= 0; completed <= 0; completed_has_data <= 0;
            completed_row <= 0; completed_bank <= 0;
        end else begin
            if (line_start && y == v_active)
                frame_toggle <= !frame_toggle;
            if (!memory_online) begin
                busy <= 0;
                completed <= 0;
                display_valid <= 0;
            end else begin
                if (arrived) begin
                    busy <= 0;
                    completed <= 1;
                    completed_row <= request_row;
                    completed_bank <= request_bank;
                    completed_has_data <= has_sync;
                end
                if (line_start && enable && y == top - 1'b1) begin
                    display_valid <= 0;
                    if (!busy || arrived) begin
                        request_row <= 0;
                        request_bank <= 0;
                        request_toggle <= !request_toggle;
                        busy <= 1;
                        completed <= 0;
                    end
                end else if (line_start && enable && y >= top && y < bottom) begin
                    if (arrived && request_row == row[6:0]) begin
                        display_bank <= request_bank;
                        display_valid <= has_sync;
                    end else begin
                        display_bank <= completed_bank;
                        display_valid <= completed && completed_row == row[6:0] &&
                                         completed_has_data;
                    end
                    completed <= 0;
                    if (y + 1'b1 < bottom && (!busy || arrived)) begin
                        request_row <= row[6:0] + 1'b1;
                        request_bank <= !row[0];
                        request_toggle <= !request_toggle;
                        busy <= 1;
                    end
                end else if (line_start && (!enable || y >= bottom)) begin
                    display_valid <= 0;
                end
            end
        end
    end
endmodule

`default_nettype wire
