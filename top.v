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
    output wire [2:0] tmds_d_n,
    output wire O_sdram_clk, O_sdram_cke, O_sdram_cs_n,
    output wire O_sdram_cas_n, O_sdram_ras_n, O_sdram_wen_n,
    inout wire [31:0] IO_sdram_dq,
    output wire [10:0] O_sdram_addr,
    output wire [1:0] O_sdram_ba,
    output wire [3:0] O_sdram_dqm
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
    wire main_config_update_toggle;
    reg main_config_toggle = 0;
    wire main_config_ack_toggle;
    reg [127:0] main_callsign = {16{8'h20}};
    reg [4:0] main_callsign_length = 0;
    reg [127:0] main_callsign_colors = {16{8'hff}};
    reg [127:0] main_frequency = {16{8'h20}};
    reg [4:0] main_frequency_length = 0;
    reg [23:0] main_frequency_color = 24'h4080ff;
    reg [127:0] main_alert = {16{8'h20}};
    reg [4:0] main_alert_length = 0;
    reg [23:0] main_alert_color = 24'hff0000;
    reg main_alert_blink = 0;
    wire spectrum_packet_ready_toggle;
    wire spectrum_packet_ack_toggle;
    wire [0:0] spectrum_write_bank;
    wire [0:0] spectrum_frame_write_bank;
    wire spectrum_config_toggle;
    wire spectrum_config_ack_toggle;
    wire spectrum_write_en;
    wire [10:0] spectrum_write_addr;
    wire [7:0] spectrum_write_data;
    wire spectrum_enable;
    wire [15:0] spectrum_range_low, spectrum_range_high;
    wire spectrum_passband_enable, spectrum_notch_enable, spectrum_contour_enable;
    wire [9:0] spectrum_passband_left, spectrum_passband_right;
    wire [9:0] spectrum_notch_position, spectrum_notch_left, spectrum_notch_right;
    wire [9:0] spectrum_contour_position, spectrum_contour_width;
    wire [127:0] spectrum_width_text, spectrum_shift_text, spectrum_notch_text, spectrum_contour_text;
    wire [4:0] spectrum_width_length, spectrum_shift_length, spectrum_notch_text_length, spectrum_contour_text_length;
    wire spectrum_fresh_frame;
    wire [0:0] spectrum_read_bank;
    wire [7:0] spectrum_read_data;
    wire [10:0] spectrum_read_addr;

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
        .alert_phase(alert_phase),
        .config_update_toggle(main_config_update_toggle)
    );

    reg main_config_update_seen = 0;
    reg main_config_pending = 0;
    reg main_config_inflight = 0;
    reg main_config_ack_meta = 0;
    reg main_config_ack_sync = 0;

    always @(posedge clk) begin
        main_config_ack_meta <= main_config_ack_toggle;
        main_config_ack_sync <= main_config_ack_meta;

        if (!locked) begin
            main_config_pending <= 1;
            main_config_inflight <= 0;
        end else if (main_config_update_seen != main_config_update_toggle) begin
            main_config_update_seen <= main_config_update_toggle;
            main_config_pending <= 1;
        end else if (main_config_inflight && main_config_ack_sync == main_config_toggle) begin
            main_config_inflight <= 0;
        end else if (!main_config_inflight && main_config_pending) begin
            main_callsign <= callsign;
            main_callsign_length <= callsign_length;
            main_callsign_colors <= callsign_colors;
            main_frequency <= frequency;
            main_frequency_length <= frequency_length;
            main_frequency_color <= frequency_color;
            main_alert <= alert;
            main_alert_length <= alert_length;
            main_alert_color <= alert_color;
            main_config_toggle <= ~main_config_toggle;
            main_config_pending <= 0;
            main_config_inflight <= 1;
        end
    end

    spectrum_protocol spectrum (
        .clk(clk), .rx_data(received_byte), .rx_valid(received_valid),
        .packet_ack_toggle(spectrum_packet_ack_toggle),
        .read_bank(spectrum_read_bank),
        .config_ack_toggle(spectrum_config_ack_toggle),
        .packet_ready_toggle(spectrum_packet_ready_toggle),
        .write_bank(spectrum_write_bank),
        .frame_write_bank(spectrum_frame_write_bank),
        .config_toggle(spectrum_config_toggle), .write_en(spectrum_write_en),
        .write_addr(spectrum_write_addr), .write_data(spectrum_write_data),
        .spectrum_enable(spectrum_enable),
        .range_low(spectrum_range_low), .range_high(spectrum_range_high),
        .passband_enable(spectrum_passband_enable),
        .passband_left(spectrum_passband_left), .passband_right(spectrum_passband_right),
        .notch_enable(spectrum_notch_enable),
        .notch_position(spectrum_notch_position),
        .notch_left(spectrum_notch_left), .notch_right(spectrum_notch_right),
        .contour_enable(spectrum_contour_enable),
        .contour_position(spectrum_contour_position), .contour_width(spectrum_contour_width),
        .width_text(spectrum_width_text), .width_length(spectrum_width_length),
        .shift_text(spectrum_shift_text), .shift_length(spectrum_shift_length),
        .notch_text(spectrum_notch_text), .notch_text_length(spectrum_notch_text_length),
        .contour_text(spectrum_contour_text), .contour_text_length(spectrum_contour_text_length),
        .fresh_frame(spectrum_fresh_frame)
    );

    spectrum_buffer spectrum_bram (
        .write_clk(clk),
        .write_en(spectrum_write_en),
        .write_bank(spectrum_frame_write_bank),
        .write_addr(spectrum_write_addr),
        .write_data(spectrum_write_data),
        .read_clk(pixel_clk),
        .read_bank(spectrum_read_bank),
        .read_addr(spectrum_read_addr),
        .read_data(spectrum_read_data)
    );

    device_id_response #(.CLK_HZ(27000000), .BAUD(UART_BAUD)) id_response (
        .clk(clk), .request(identify_request), .tx(uart_tx)
    );

    wire pixel_reset_async = !locked;
    reg pixel_reset_sync0 = 1'b1;
    reg pixel_reset_sync1 = 1'b1;
    always @(posedge pixel_clk) begin
        pixel_reset_sync0 <= pixel_reset_async;
        pixel_reset_sync1 <= pixel_reset_sync0;
    end
    wire pixel_reset = pixel_reset_sync1;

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
        .HCLKIN(serial_clk), .RESETN(!pixel_reset_async), .CALIB(1'b1),
        .CLKOUT(pixel_clk)
    );

    wire memory_clk, memory_clk_shifted, memory_locked;
    rPLL #(
        .FCLKIN("27"), .IDIV_SEL(1), .FBDIV_SEL(1), .ODIV_SEL(32),
        .PSDA_SEL("1000"), .DUTYDA_SEL("1000"), .DEVICE("GW2AR-18C")
    ) memory_pll (
        .CLKIN(clk), .CLKOUT(memory_clk), .CLKOUTP(memory_clk_shifted),
        .LOCK(memory_locked), .RESET(1'b0), .RESET_P(1'b0), .CLKFB(1'b0),
        .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0),
        .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b0)
    );
    reg [1:0] memory_reset_sync = 2'b11;
    always @(posedge memory_clk or negedge memory_locked) begin
        if (!memory_locked) memory_reset_sync <= 2'b11;
        else memory_reset_sync <= {memory_reset_sync[0], 1'b0};
    end
    wire memory_reset = memory_reset_sync[1];
    wire memory_initialized, memory_ready, memory_done;
    wire memory_valid, memory_write;
    wire [22:0] memory_address;
    wire [7:0] memory_write_data, memory_read_data;
    wire memory_testing, memory_passed, memory_failed;
    sdram_manager memory (
        .clk(memory_clk), .clk_sdram(memory_clk_shifted), .reset(memory_reset),
        .valid(memory_valid), .write(memory_write), .address(memory_address),
        .write_data(memory_write_data), .ready(memory_ready), .done(memory_done),
        .read_data(memory_read_data), .initialized(memory_initialized),
        .SDRAM_DQ(IO_sdram_dq), .SDRAM_A(O_sdram_addr), .SDRAM_BA(O_sdram_ba),
        .SDRAM_nCS(O_sdram_cs_n), .SDRAM_nWE(O_sdram_wen_n),
        .SDRAM_nRAS(O_sdram_ras_n), .SDRAM_nCAS(O_sdram_cas_n),
        .SDRAM_CLK(O_sdram_clk), .SDRAM_CKE(O_sdram_cke), .SDRAM_DQM(O_sdram_dqm)
    );
    sdram_selftest memory_test (
        .clk(memory_clk), .reset(memory_reset), .initialized(memory_initialized),
        .valid(memory_valid), .write(memory_write), .address(memory_address),
        .write_data(memory_write_data), .ready(memory_ready), .done(memory_done),
        .read_data(memory_read_data), .started(memory_testing),
        .passed(memory_passed), .failed(memory_failed)
    );

    wire hs, vs, active;
    wire [23:0] rgb;
    video #(.SDRAM_STATUS_ENABLE(1)) picture (
        .clk(pixel_clk), .reset(pixel_reset),
        .sdram_testing(memory_testing), .sdram_passed(memory_passed),
        .sdram_failed(memory_failed),
        .h_active(12'd1280), .h_total(12'd1650),
        .h_sync_start(12'd1390), .h_sync_end(12'd1430),
        .h_sync_positive(1'b1),
        .v_active(12'd720), .v_total(12'd750),
        .v_sync_start(12'd725), .v_sync_end(12'd730),
        .v_sync_positive(1'b1),
        .callsign(main_callsign), .callsign_length(main_callsign_length),
        .callsign_colors(main_callsign_colors),
        .frequency(main_frequency), .frequency_length(main_frequency_length),
        .frequency_color(main_frequency_color),
        .alert(main_alert), .alert_length(main_alert_length),
        .alert_color(main_alert_color), .alert_phase(alert_phase),
        .main_config_toggle(main_config_toggle),
        .main_config_ack_toggle(main_config_ack_toggle),
        .packet_ready_toggle(spectrum_packet_ready_toggle),
        .packet_ack_toggle(spectrum_packet_ack_toggle),
        .spectrum_read_bank(spectrum_read_bank),
        .spectrum_config_toggle(spectrum_config_toggle),
        .spectrum_config_ack_toggle(spectrum_config_ack_toggle),
        .spectrum_enable(spectrum_enable),
        .passband_enable(spectrum_passband_enable),
        .passband_left(spectrum_passband_left), .passband_right(spectrum_passband_right),
        .notch_enable(spectrum_notch_enable),
        .notch_position(spectrum_notch_position),
        .notch_left(spectrum_notch_left), .notch_right(spectrum_notch_right),
        .contour_enable(spectrum_contour_enable),
        .contour_position(spectrum_contour_position), .contour_width(spectrum_contour_width),
        .width_text(spectrum_width_text), .width_length(spectrum_width_length),
        .shift_text(spectrum_shift_text), .shift_length(spectrum_shift_length),
        .notch_text(spectrum_notch_text), .notch_text_length(spectrum_notch_text_length),
        .contour_text(spectrum_contour_text), .contour_text_length(spectrum_contour_text_length),
        .spectrum_read_addr(spectrum_read_addr),
        .spectrum_amplitude(spectrum_read_data),
        .spectrum_fresh_frame(spectrum_fresh_frame),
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
            .PCLK(pixel_clk), .FCLK(serial_clk), .RESET(pixel_reset_async),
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
