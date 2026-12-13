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
    wire memory_clk, memory_clk_shifted, memory_locked;
    wire [7:0] received_byte;
    wire received_valid;
    wire identify_request;
    wire clear_all_request;
    wire status_clear_busy, spectrum_clear_busy, waterfall_clear_busy;
    reg clear_all_pending = 0;
    reg clear_all_done_toggle = 0;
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
    wire waterfall_config_toggle, waterfall_config_ack, waterfall_memory_ack;
    wire waterfall_mode, waterfall_range_valid;
    wire [3:0] waterfall_flags;
    wire [7:0] waterfall_shade;
    wire [31:0] waterfall_center, waterfall_left, waterfall_right, waterfall_range_id;
    wire [15:0] waterfall_clear_revision;
    wire [127:0] waterfall_label0, waterfall_label1, waterfall_label2;
    wire [4:0] waterfall_length0, waterfall_length1, waterfall_length2;
    wire waterfall_line_pending, waterfall_sample_write;
    wire [15:0] waterfall_sequence;
    wire [31:0] waterfall_line_range_id;
    wire [10:0] waterfall_sample_address, waterfall_stage_address;
    wire [7:0] waterfall_sample_data, waterfall_stage_data;
    wire waterfall_line_release;
    reg waterfall_release_negedge = 0, waterfall_memory_ack_negedge = 0;
    reg waterfall_release_meta = 0, waterfall_release_sync = 0;
    wire waterfall_frame_toggle, waterfall_read_toggle, waterfall_request_bank;
    wire [6:0] waterfall_read_row;
    wire waterfall_read_ack, waterfall_read_has_data;
    wire waterfall_display_bank, waterfall_buffer_write, waterfall_buffer_bank;
    wire [8:0] waterfall_buffer_address;
    wire [31:0] waterfall_buffer_data;
    wire [10:0] waterfall_pixel_address;
    wire [7:0] waterfall_pixel_data;
    wire status_panel_config_toggle;
    wire status_panel_visible;
    wire [4:0] status_panel_count;
    wire status_panel_ack_toggle;
    wire status_write_enable, status_write_bank, status_order_write_enable;
    wire status_order_write_bank, status_panel_read_bank;
    wire [3:0] status_write_object, status_order_write_address, status_order_write_data;
    wire [3:0] status_work_address, status_order_address, status_order_data;
    wire [3:0] status_descriptor_address;
    wire [4:0] status_write_offset;
    wire [7:0] status_write_data, status_text_address, status_text_data;
    wire [87:0] status_descriptor, status_work_descriptor;

    uart_rx #(.CLK_HZ(27000000), .BAUD(UART_BAUD)) receiver (
        .clk(clk),
        .rx(uart_rx),
        .data(received_byte),
        .data_valid(received_valid)
    );

    uart_activity_led activity_led (
        .clk(clk), .activity(received_valid), .led_n(uart_led_n)
    );

    wire callsign_rx_valid;
    uart_ascii_gate callsign_gate (
        .clk(clk), .rx_data(received_byte), .rx_valid(received_valid),
        .ascii_valid(callsign_rx_valid)
    );

    callsign_protocol protocol (
        .clk(clk),
        .rx_data(received_byte),
        .rx_valid(callsign_rx_valid),
        .identify_request(identify_request),
        .clear_all_request(clear_all_request),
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

    status_panel_banked_protocol status_panel (
        .clk(clk), .reset(!locked),
        .rx_data(received_byte), .rx_valid(received_valid),
        .clear_request(clear_all_request), .clear_busy(status_clear_busy),
        .pixel_ack_toggle(status_panel_ack_toggle),
        .config_toggle(status_panel_config_toggle),
        .visible(status_panel_visible), .object_count(status_panel_count),
        .write_enable(status_write_enable), .write_bank(status_write_bank),
        .write_object(status_write_object), .write_offset(status_write_offset),
        .write_data(status_write_data), .order_write_enable(status_order_write_enable),
        .order_write_bank(status_order_write_bank),
        .order_write_address(status_order_write_address),
        .order_write_data(status_order_write_data),
        .work_address(status_work_address), .work_descriptor(status_work_descriptor)
    );
    status_panel_banked_memory status_panel_memory (
        .write_clk(clk), .write_enable(status_write_enable), .write_bank(status_write_bank),
        .write_object(status_write_object), .write_offset(status_write_offset),
        .write_data(status_write_data), .order_write_enable(status_order_write_enable),
        .order_write_bank(status_order_write_bank),
        .order_write_address(status_order_write_address),
        .order_write_data(status_order_write_data),
        .work_address(status_work_address), .work_descriptor(status_work_descriptor),
        .read_clk(pixel_clk), .read_bank(status_panel_read_bank),
        .order_address(status_order_address), .order_data(status_order_data),
        .read_object(status_descriptor_address), .descriptor(status_descriptor),
        .text_address(status_text_address), .text_data(status_text_data)
    );

    waterfall_config_protocol waterfall_config (
        .clk(clk), .reset(!locked), .rx_data(received_byte), .rx_valid(received_valid),
        .clear_request(clear_all_request), .clear_busy(waterfall_clear_busy),
        .pixel_ack(waterfall_config_ack), .memory_ack(waterfall_memory_ack_negedge),
        .config_toggle(waterfall_config_toggle), .display_mode(waterfall_mode),
        .overlay_flags(waterfall_flags), .overlay_intensity(waterfall_shade),
        .center(waterfall_center), .left(waterfall_left), .right(waterfall_right),
        .range_id(waterfall_range_id), .range_valid(waterfall_range_valid),
        .clear_revision(waterfall_clear_revision),
        .label0(waterfall_label0), .label1(waterfall_label1), .label2(waterfall_label2),
        .length0(waterfall_length0), .length1(waterfall_length1), .length2(waterfall_length2)
    );
    waterfall_protocol waterfall_receiver (
        .clk(clk), .reset(!locked), .rx_data(received_byte), .rx_valid(received_valid),
        .line_release(waterfall_release_sync), .line_pending(waterfall_line_pending),
        .line_sequence(waterfall_sequence), .line_range_id(waterfall_line_range_id),
        .sample_write(waterfall_sample_write), .sample_address(waterfall_sample_address),
        .sample_data(waterfall_sample_data)
    );
    always @(posedge clk) begin
        waterfall_release_meta <= waterfall_release_negedge;
        waterfall_release_sync <= waterfall_release_meta;
    end
    waterfall_staging_buffer waterfall_staging (
        .write_clk(clk), .write_enable(waterfall_sample_write),
        .write_address(waterfall_sample_address), .write_data(waterfall_sample_data),
        .read_clk(memory_clk), .read_address(waterfall_stage_address),
        .read_data(waterfall_stage_data)
    );
    waterfall_line_buffer waterfall_lines (
        .write_clk(memory_clk), .write_enable(waterfall_buffer_write),
        .write_bank(waterfall_buffer_bank), .write_address(waterfall_buffer_address),
        .write_data(waterfall_buffer_data), .read_clk(pixel_clk),
        .read_bank(waterfall_display_bank), .read_address(waterfall_pixel_address),
        .read_data(waterfall_pixel_data)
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

    always @(posedge clk) begin
        if (!locked) begin
            clear_all_pending <= 0;
            clear_all_done_toggle <= 0;
        end else if (clear_all_request) begin
            clear_all_pending <= 1;
        end else if (clear_all_pending && !status_clear_busy &&
                     !spectrum_clear_busy && !waterfall_clear_busy &&
                     !main_config_pending && !main_config_inflight &&
                     main_config_update_seen == main_config_update_toggle) begin
            clear_all_pending <= 0;
            clear_all_done_toggle <= ~clear_all_done_toggle;
        end
    end

    spectrum_protocol spectrum (
        .clk(clk), .rx_data(received_byte), .rx_valid(received_valid),
        .clear_request(clear_all_request), .clear_busy(spectrum_clear_busy),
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
    always @(negedge memory_clk or posedge memory_reset) begin
        if (memory_reset) begin
            waterfall_release_negedge <= 0;
            waterfall_memory_ack_negedge <= 0;
        end else begin
            waterfall_release_negedge <= waterfall_line_release;
            waterfall_memory_ack_negedge <= waterfall_memory_ack;
        end
    end
    wire memory_initialized, memory_ready, memory_done;
    wire memory_valid, memory_write, memory_word_valid;
    wire [22:0] memory_address;
    wire [22:0] memory_word_address;
    wire [7:0] memory_write_data;
    wire [31:0] memory_read_word;
    sdram_manager #(.READ_BURST_8(1)) memory (
        .clk(memory_clk), .clk_sdram(memory_clk_shifted), .reset(memory_reset),
        .valid(memory_valid), .write(memory_write), .address(memory_address),
        .write_data(memory_write_data), .ready(memory_ready), .done(memory_done),
        .read_data(), .read_word_valid(memory_word_valid), .read_word(memory_read_word),
        .read_word_address(memory_word_address),
        .initialized(memory_initialized),
        .SDRAM_DQ(IO_sdram_dq), .SDRAM_A(O_sdram_addr), .SDRAM_BA(O_sdram_ba),
        .SDRAM_nCS(O_sdram_cs_n), .SDRAM_nWE(O_sdram_wen_n),
        .SDRAM_nRAS(O_sdram_ras_n), .SDRAM_nCAS(O_sdram_cas_n),
        .SDRAM_CLK(O_sdram_clk), .SDRAM_CKE(O_sdram_cke), .SDRAM_DQM(O_sdram_dqm)
    );
    waterfall_memory_bridge waterfall_memory_path (
        .clk(memory_clk), .reset(memory_reset), .initialized(memory_initialized),
        .config_toggle(waterfall_config_toggle), .config_range_id(waterfall_range_id),
        .config_range_valid(waterfall_range_valid),
        .config_clear_revision(waterfall_clear_revision), .config_ack(waterfall_memory_ack),
        .frame_toggle(waterfall_frame_toggle),
        .read_toggle(waterfall_read_toggle), .read_row(waterfall_read_row),
        .read_bank(waterfall_request_bank), .read_ack(waterfall_read_ack),
        .read_has_data(waterfall_read_has_data),
        .line_pending(waterfall_line_pending), .line_range_id(waterfall_line_range_id),
        .line_release(waterfall_line_release),
        .stage_address(waterfall_stage_address), .stage_data(waterfall_stage_data),
        .buffer_write(waterfall_buffer_write), .buffer_bank(waterfall_buffer_bank),
        .buffer_address(waterfall_buffer_address), .buffer_data(waterfall_buffer_data),
        .memory_valid(memory_valid), .memory_write(memory_write),
        .memory_address(memory_address), .memory_write_data(memory_write_data),
        .memory_ready(memory_ready), .memory_done(memory_done),
        .read_word_valid(memory_word_valid), .read_word(memory_read_word),
        .read_word_address(memory_word_address)
    );
    reg waterfall_online_meta = 0, waterfall_online = 0;
    always @(posedge pixel_clk) begin
        if (pixel_reset) begin
            waterfall_online_meta <= 0;
            waterfall_online <= 0;
        end else begin
            waterfall_online_meta <= memory_initialized && !memory_reset;
            waterfall_online <= waterfall_online_meta;
        end
    end

    wire hs, vs, active;
    wire [23:0] rgb;
    video #(.WATERFALL_ENABLE(1)) picture (
        .clk(pixel_clk), .reset(pixel_reset),
        .sdram_testing(1'b0), .sdram_passed(1'b0), .sdram_failed(1'b0),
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
        .status_panel_config_toggle(status_panel_config_toggle),
        .status_panel_config_ack_toggle(status_panel_ack_toggle),
        .status_panel_visible(status_panel_visible),
        .status_panel_count(status_panel_count),
        .status_panel_read_bank(status_panel_read_bank),
        .status_order_address(status_order_address), .status_order_data(status_order_data),
        .status_descriptor_address(status_descriptor_address), .status_descriptor(status_descriptor),
        .status_text_address(status_text_address), .status_text_data(status_text_data),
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
        .waterfall_config_toggle(waterfall_config_toggle),
        .waterfall_memory_ack(waterfall_memory_ack),
        .waterfall_config_ack(waterfall_config_ack), .waterfall_mode(waterfall_mode),
        .waterfall_flags(waterfall_flags), .waterfall_shade(waterfall_shade),
        .waterfall_center(waterfall_center), .waterfall_left(waterfall_left),
        .waterfall_right(waterfall_right), .waterfall_label0(waterfall_label0),
        .waterfall_label1(waterfall_label1), .waterfall_label2(waterfall_label2),
        .waterfall_length0(waterfall_length0), .waterfall_length1(waterfall_length1),
        .waterfall_length2(waterfall_length2), .waterfall_memory_online(waterfall_online),
        .waterfall_read_ack(waterfall_read_ack),
        .waterfall_read_has_data(waterfall_read_has_data),
        .waterfall_frame_toggle(waterfall_frame_toggle),
        .waterfall_read_toggle(waterfall_read_toggle), .waterfall_read_row(waterfall_read_row),
        .waterfall_read_bank(waterfall_request_bank),
        .waterfall_display_bank(waterfall_display_bank),
        .waterfall_read_address(waterfall_pixel_address), .waterfall_intensity(waterfall_pixel_data),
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
