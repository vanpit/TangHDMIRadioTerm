`default_nettype none

module top(
    input wire clk,
    input wire uart_rx,
    output wire uart_tx,
    output wire uart_led_n,
    inout wire edid_scl,
    inout wire edid_sda,
    output wire tmds_clk_p,
    output wire tmds_clk_n,
    output wire [2:0] tmds_d_p,
    output wire [2:0] tmds_d_n
);
    wire serial_clk, pixel_clk, locked;
    wire [5:0] pll_idsel, pll_fbsel;
    wire mode_valid;
    wire [11:0] h_active, h_total, h_sync_start, h_sync_end;
    wire [11:0] v_active, v_total, v_sync_start, v_sync_end;
    wire h_sync_positive, v_sync_positive;
    reg [14:0] pll_settle = 0;
    reg mode_valid_d = 0;
    wire [7:0] received_byte;
    wire received_valid;
    wire identify_request;
    wire [127:0] callsign;
    wire [4:0] callsign_length;
    wire [127:0] frequency;
    wire [4:0] frequency_length;

    uart_rx #(.CLK_HZ(27000000), .BAUD(115200)) receiver (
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
        .frequency(frequency),
        .frequency_length(frequency_length)
    );

    device_id_response id_response (
        .clk(clk), .request(identify_request), .tx(uart_tx)
    );

    edid_reader display_edid (
        .clk(clk), .reset(1'b0), .ddc_scl(edid_scl), .ddc_sda(edid_sda),
        .mode_valid(mode_valid),
        .h_active(h_active), .h_total(h_total),
        .h_sync_start(h_sync_start), .h_sync_end(h_sync_end),
        .h_sync_positive(h_sync_positive),
        .v_active(v_active), .v_total(v_total),
        .v_sync_start(v_sync_start), .v_sync_end(v_sync_end),
        .v_sync_positive(v_sync_positive),
        .pll_idsel(pll_idsel), .pll_fbsel(pll_fbsel)
    );

    always @(posedge clk) begin
        mode_valid_d <= mode_valid;
        if (mode_valid && !mode_valid_d)
            pll_settle <= 15'd27000;
        else if (pll_settle != 0)
            pll_settle <= pll_settle - 1'b1;
    end

    wire pixel_reset = !locked || pll_settle != 0;

    rPLL #(
        .FCLKIN("27"),
        .IDIV_SEL(2), .FBDIV_SEL(13), .ODIV_SEL(4),
        .DYN_IDIV_SEL("true"), .DYN_FBDIV_SEL("true"),
        .DEVICE("GW2AR-18C")
    ) pll (
        .CLKIN(clk), .CLKOUT(serial_clk), .LOCK(locked),
        .RESET(1'b0), .RESET_P(1'b0), .CLKFB(1'b0),
        .FBDSEL(pll_fbsel), .IDSEL(pll_idsel), .ODSEL(6'b0),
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
        .h_active(h_active), .h_total(h_total),
        .h_sync_start(h_sync_start), .h_sync_end(h_sync_end),
        .h_sync_positive(h_sync_positive),
        .v_active(v_active), .v_total(v_total),
        .v_sync_start(v_sync_start), .v_sync_end(v_sync_end),
        .v_sync_positive(v_sync_positive),
        .callsign(callsign), .callsign_length(callsign_length),
        .frequency(frequency), .frequency_length(frequency_length),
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
