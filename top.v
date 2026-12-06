`default_nettype none

module top #(
    parameter integer UART_BAUD = 3000000
) (
    input wire clk,
    input wire uart_rx,
    output wire uart_tx,
    output wire uart_led_n,
    output wire tmds_clk_p,
    output wire tmds_clk_n,
    output wire [2:0] tmds_d_p,
    output wire [2:0] tmds_d_n
);
    wire serial_clk, pixel_clk, locked;
    wire [7:0] received_byte;
    wire received_valid;
    wire identify_request;
    wire [127:0] callsign;
    wire [4:0] callsign_length;
    wire [127:0] callsign_colors;
    wire [127:0] frequency;
    wire [4:0] frequency_length;
    wire [23:0] frequency_color;
    wire [127:0] alert;
    wire [4:0] alert_length;
    wire [23:0] alert_color;
    wire alert_blink, alert_phase;

    uart_rx #(.CLK_HZ(27000000), .BAUD(UART_BAUD)) receiver (
        .clk(clk),
        .rx(uart_rx),
        .data(received_byte),
        .data_valid(received_valid)
    );

    uart_activity_led activity_led (
        .clk(clk), .activity(received_valid), .led_n(uart_led_n)
    );

    callsign_protocol protocol (
        .clk(clk),
        .rx_data(received_byte),
        .rx_valid(received_valid),
        .identify_request(identify_request),
        .callsign(callsign),
        .callsign_length(callsign_length),
        .callsign_colors(callsign_colors),
        .frequency(frequency),
        .frequency_length(frequency_length),
        .frequency_color(frequency_color),
        .alert(alert), .alert_length(alert_length),
        .alert_color(alert_color), .alert_blink(alert_blink),
        .alert_phase(alert_phase)
    );

    device_id_response #(.CLK_HZ(27000000), .BAUD(UART_BAUD)) id_response (
        .clk(clk), .request(identify_request), .tx(uart_tx)
    );

    wire pixel_reset = !locked;

    rPLL #(
        .FCLKIN("27"),
        .IDIV_SEL(3), .FBDIV_SEL(54), .ODIV_SEL(2),
        .DEVICE("GW2AR-18C")
    ) pll (
        .CLKIN(clk), .CLKOUT(serial_clk), .LOCK(locked),
        .RESET(1'b0), .RESET_P(1'b0), .CLKFB(1'b0),
        .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0),
        .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b0)
    );
    CLKDIV #(.DIV_MODE("5"), .GSREN("false")) divider (
        .HCLKIN(serial_clk), .RESETN(!pixel_reset), .CALIB(1'b1),
        .CLKOUT(pixel_clk)
    );

    wire hs, vs, active;
    wire [23:0] rgb;
    video picture (
        .clk(pixel_clk), .reset(pixel_reset),
        .h_active(12'd1280), .h_total(12'd1650),
        .h_sync_start(12'd1390), .h_sync_end(12'd1430),
        .h_sync_positive(1'b1),
        .v_active(12'd720), .v_total(12'd750),
        .v_sync_start(12'd725), .v_sync_end(12'd730),
        .v_sync_positive(1'b1),
        .callsign(callsign), .callsign_length(callsign_length),
        .callsign_colors(callsign_colors),
        .frequency(frequency), .frequency_length(frequency_length),
        .frequency_color(frequency_color),
        .alert(alert), .alert_length(alert_length),
        .alert_color(alert_color), .alert_phase(alert_phase),
        .hsync(hs), .vsync(vs),
        .active(active), .rgb(rgb)
    );

    wire [9:0] symbols [0:2];
    tmds blue  (.clk(pixel_clk), .reset(pixel_reset), .active(active), .control({vs, hs}), .data(rgb[7:0]),   .encoded(symbols[0]));
    tmds green (.clk(pixel_clk), .reset(pixel_reset), .active(active), .control(2'b00),     .data(rgb[15:8]),  .encoded(symbols[1]));
    tmds red   (.clk(pixel_clk), .reset(pixel_reset), .active(active), .control(2'b00),     .data(rgb[23:16]), .encoded(symbols[2]));

    wire [2:0] serial_data;
    genvar i;
    generate for (i = 0; i < 3; i = i + 1) begin: lanes
        OSER10 serializer (
            .PCLK(pixel_clk), .FCLK(serial_clk), .RESET(pixel_reset),
            .D0(symbols[i][0]), .D1(symbols[i][1]),
            .D2(symbols[i][2]), .D3(symbols[i][3]),
            .D4(symbols[i][4]), .D5(symbols[i][5]),
            .D6(symbols[i][6]), .D7(symbols[i][7]),
            .D8(symbols[i][8]), .D9(symbols[i][9]),
            .Q(serial_data[i])
        );
        TLVDS_OBUF buffer (.I(serial_data[i]), .O(tmds_d_p[i]), .OB(tmds_d_n[i]));
    end endgenerate
    TLVDS_OBUF clock_buffer (.I(pixel_clk), .O(tmds_clk_p), .OB(tmds_clk_n));
endmodule

`default_nettype wire
