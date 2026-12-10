`timescale 1ns/1ps

module status_panel_line_renderer_sim;
    reg clk = 0, reset = 1, visible = 1;
    reg [4:0] panel_count = 16;
    reg [11:0] x = 0, next_y = 0;
    reg [11:0] clip_left = 0, clip_top = 0, clip_right = 159, clip_bottom = 120;
    wire [3:0] order_address, descriptor_address;
    wire [7:0] text_address;
    reg [3:0] order_data = 0;
    reg [87:0] descriptor = 0;
    reg [7:0] text_data = 0;
    wire pixel_on;
    wire [23:0] color;
    reg [3:0] order_mem [0:15];
    reg [87:0] desc_mem [0:15];
    reg [7:0] text_mem [0:255];
    integer ox [0:15], oy [0:15], os [0:15], olen [0:15], oflag [0:15];
    reg [23:0] ocolor [0:15];
    integer scales [0:5];
    integer boundary_y [0:7];
    integer i, j, s, scenario, yy, xx, temp, errors, checks, plus_checks;
    reg [11:0] probe_y;
    reg [87:0] probe_descriptor;
    reg expected;
    reg [23:0] expected_color;

    always #5 clk = !clk;
    always @(posedge clk) begin
        order_data <= order_mem[order_address];
        descriptor <= desc_mem[descriptor_address];
        text_data <= text_mem[text_address];
    end
    status_panel_line_renderer dut (
        .clk(clk), .reset(reset), .x(x), .h_active(12'd160), .next_y(next_y),
        .panel_visible(visible), .panel_count(panel_count),
        .clip_left(clip_left), .clip_top(clip_top),
        .clip_right(clip_right), .clip_bottom(clip_bottom),
        .order_address(order_address), .order_data(order_data),
        .descriptor_address(descriptor_address), .descriptor(descriptor),
        .text_address(text_address), .text_data(text_data),
        .pixel_on(pixel_on), .color(color)
    );

    function glyph_model;
        input [7:0] ch;
        input integer gx, gy;
        reg [4:0] bits;
        begin
            bits = 0;
            if (ch == "A") begin
                case (gy)
                    0: bits = 5'b01110;
                    1, 2, 4, 5, 6: bits = 5'b10001;
                    3: bits = 5'b11111;
                endcase
            end else if (ch == "B") begin
                case (gy)
                    0, 3, 6: bits = 5'b11110;
                    1, 2, 4, 5: bits = 5'b10001;
                endcase
            end else if (ch == "+") begin
                case (gy)
                    1, 2, 4, 5: bits = 5'b00100;
                    3: bits = 5'b11111;
                endcase
            end
            glyph_model = gx < 5 ? bits[4-gx] : 0;
        end
    endfunction

    task configure;
        input integer size, test_scenario;
        begin
            for (i = 0; i < 16; i = i + 1) begin
                ox[i] = 5 + ((i-4) % 6) * 25;
                oy[i] = 92 + ((i-4) / 6) * 10;
                os[i] = 1; olen[i] = 1; oflag[i] = 1;
                ocolor[i] = 24'h400000 + i * 24'h000101;
                for (j = 0; j < 16; j = j + 1)
                    text_mem[i*16+j] = j % 2 ? "B" : "A";
                order_mem[i] = i;
            end
            ox[0] = 20; oy[0] = 20; os[0] = size; olen[0] = 2;
            ocolor[0] = 24'h4080ff; text_mem[0] = "A"; text_mem[1] = "B";
            ox[1] = 20; oy[1] = 23 + 7*size; os[1] = 1; olen[1] = 1;
            ocolor[1] = 24'hff2301; text_mem[16] = "B";
            ox[2] = 20 + 12*size; oy[2] = 20; os[2] = 1; olen[2] = 1;
            ocolor[2] = 24'h20ff20; text_mem[32] = "A";
            ox[3] = 140; oy[3] = 20; os[3] = 1; olen[3] = 3;
            ocolor[3] = 24'hffffff;
            if (test_scenario == 2) oflag[0] = 0;
            if (test_scenario == 4) begin
                olen[0] = 16;
                ox[2] = 116;
            end
            if (test_scenario == 6) begin
                ox[0] = 0; ox[1] = 0; ox[2] = 12;
            end
            if (test_scenario == 7) olen[0] = 1;
            for (i = 0; i < 16; i = i + 1) begin
                desc_mem[i] = 0;
                desc_mem[i][7:0] = i;
                desc_mem[i][23:8] = ox[i];
                desc_mem[i][39:24] = oy[i];
                desc_mem[i][47:40] = os[i];
                desc_mem[i][55:48] = ocolor[i][23:16];
                desc_mem[i][63:56] = ocolor[i][15:8];
                desc_mem[i][71:64] = ocolor[i][7:0];
                desc_mem[i][79:72] = oflag[i];
                desc_mem[i][87:80] = olen[i];
            end
            for (i = 0; i < 16; i = i + 1)
                for (j = i + 1; j < 16; j = j + 1)
                    if (ox[order_mem[j]] < ox[order_mem[i]]) begin
                        temp = order_mem[i];
                        order_mem[i] = order_mem[j];
                        order_mem[j] = temp;
                    end
            if (test_scenario == 7) begin
                order_mem[0] = 0;
                text_mem[0] = "+";
            end
        end
    endtask

    task model;
        input integer px, py;
        integer k, local_x, local_y, ci, gx;
        begin
            expected = 0;
            expected_color = 0;
            for (k = 0; k < 16; k = k + 1) begin
                if (visible && k < panel_count && oflag[k] &&
                    px >= clip_left && px <= clip_right &&
                    py >= clip_top && py < clip_bottom &&
                    px >= ox[k] && px < ox[k] + 6*os[k]*olen[k] &&
                    py >= oy[k] && py < oy[k] + 7*os[k]) begin
                    local_x = (px - ox[k]) / os[k];
                    local_y = (py - oy[k]) / os[k];
                    ci = local_x / 6;
                    gx = local_x % 6;
                    if (glyph_model(text_mem[k*16+ci], gx, local_y)) begin
                        expected = 1;
                        expected_color = ocolor[k];
                    end
                end
            end
        end
    endtask

    initial begin
        scales[0] = 1; scales[1] = 2; scales[2] = 3;
        scales[3] = 4; scales[4] = 6; scales[5] = 8;
        errors = 0; checks = 0; plus_checks = 0;
        for (scenario = 0; scenario < 8; scenario = scenario + 1) begin
            visible = scenario != 1;
            panel_count = scenario == 5 ? 0 : (scenario == 7 ? 1 : 16);
            clip_left = scenario == 3 ? 25 : 0;
            clip_right = scenario == 3 ? 147 : 159;
            clip_top = scenario == 3 ? 22 : 0;
            clip_bottom = scenario == 3 ? 100 : 120;
            for (s = 0; s < (scenario >= 4 ? 1 : 6); s = s + 1) begin
                configure(scales[s], scenario);
                @(negedge clk); reset = 1;
                repeat (3) @(negedge clk);
                reset = 0;
                for (yy = 17; yy <= 110; yy = yy + 1) begin
                    for (xx = 0; xx < 280; xx = xx + 1) begin
                        @(negedge clk);
                        x = xx; next_y = yy + 1;
                        @(posedge clk); #1;
                        if (yy > 17 && xx >= 1 && xx <= 160) begin
                            model(xx-1, yy);
                            checks = checks + 1;
                            if (scenario == 7 && xx-1 >= 20 && xx-1 < 25 &&
                                yy >= 20 && yy < 27)
                                plus_checks = plus_checks + 1;
                            if (pixel_on !== expected ||
                                (expected && color !== expected_color)) begin
                                if (errors < 12)
                                    $display("Mismatch case=%0d scale=%0d x=%0d y=%0d got=%b color=%h expected=%b color=%h",
                                        scenario, scales[s], xx-1, yy, pixel_on, color,
                                        expected, expected_color);
                                errors = errors + 1;
                            end
                        end
                    end
                end
            end
        end
        if (plus_checks != 35) $fatal(1, "plus coverage: checked %0d pixels, expected 35", plus_checks);
        reset = 1;
        clip_top = 0; clip_bottom = 4095;
        boundary_y[0] = 0; boundary_y[1] = 1;
        boundary_y[2] = 7; boundary_y[3] = 8;
        boundary_y[4] = 55; boundary_y[5] = 4080;
        boundary_y[6] = 4094; boundary_y[7] = 4095;
        force dut.prepared_y = probe_y;
        force dut.descriptor = probe_descriptor;
        for (i = 0; i < 8; i = i + 1)
            for (j = 0; j < 8; j = j + 1)
                for (s = 0; s < 7; s = s + 1) begin
                    probe_y = boundary_y[i];
                    probe_descriptor = 0;
                    probe_descriptor[39:24] = boundary_y[j];
                    probe_descriptor[47:40] = s == 6 ? 255 : scales[s];
                    probe_descriptor[72] = 1;
                    probe_descriptor[87:80] = 1;
                    #1;
                    expected = boundary_y[i] < 4095 &&
                               boundary_y[i] >= boundary_y[j] &&
                               boundary_y[i] < boundary_y[j] +
                                   7 * (s == 6 ? 255 : scales[s]);
                    if (dut.object_on_line !== expected) begin
                        $display("Line bounds mismatch y=%0d object_y=%0d scale=%0d",
                                 boundary_y[i], boundary_y[j], probe_descriptor[47:40]);
                        errors = errors + 1;
                    end
                end
        release dut.prepared_y;
        release dut.descriptor;
        if (errors) $fatal(1, "line renderer: %0d errors in %0d pixels", errors, checks);
        $display("PASS: line renderer: %0d independently modeled pixels, including %0d plus pixels", checks, plus_checks);
        $finish;
    end
endmodule
