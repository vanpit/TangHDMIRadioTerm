`timescale 1ns/1ps
`default_nettype none

module edid_reader_sim;
    reg clk = 0;
    wire scl;
    tri1 sda;
    wire mode_valid;
    wire [11:0] h_active, h_total, h_sync_start, h_sync_end;
    wire [11:0] v_active, v_total, v_sync_start, v_sync_end;
    wire h_sync_positive, v_sync_positive;
    wire [5:0] pll_idsel, pll_fbsel;
    integer i;
    integer sum;

    always #5 clk = ~clk;

    edid_reader dut (
        .clk(clk), .reset(1'b0), .ddc_scl(scl), .ddc_sda(sda),
        .mode_valid(mode_valid),
        .h_active(h_active), .h_total(h_total),
        .h_sync_start(h_sync_start), .h_sync_end(h_sync_end),
        .h_sync_positive(h_sync_positive),
        .v_active(v_active), .v_total(v_total),
        .v_sync_start(v_sync_start), .v_sync_end(v_sync_end),
        .v_sync_positive(v_sync_positive),
        .pll_idsel(pll_idsel), .pll_fbsel(pll_fbsel)
    );

    initial begin
        for (i = 0; i < 128; i = i + 1)
            dut.edid[i] = 0;
        dut.edid[1] = 8'hff;
        dut.edid[2] = 8'hff;
        dut.edid[3] = 8'hff;
        dut.edid[4] = 8'hff;
        dut.edid[5] = 8'hff;
        dut.edid[6] = 8'hff;

        dut.edid[38] = 8'h45;
        dut.edid[39] = 8'h40;

        dut.edid[54] = 8'h01;
        dut.edid[55] = 8'h1d;
        dut.edid[56] = 8'h00;
        dut.edid[57] = 8'h72;
        dut.edid[58] = 8'h51;
        dut.edid[59] = 8'hd0;
        dut.edid[60] = 8'h1e;
        dut.edid[61] = 8'h20;
        dut.edid[62] = 8'h6e;
        dut.edid[63] = 8'h28;
        dut.edid[64] = 8'h55;
        dut.edid[65] = 8'h00;
        dut.edid[71] = 8'h1e;

        dut.edid[72] = 8'hd6;
        dut.edid[73] = 8'h09;
        dut.edid[74] = 8'h80;
        dut.edid[75] = 8'ha0;
        dut.edid[76] = 8'h20;
        dut.edid[77] = 8'he0;
        dut.edid[78] = 8'h2d;
        dut.edid[79] = 8'h10;
        dut.edid[80] = 8'h10;
        dut.edid[81] = 8'h60;
        dut.edid[82] = 8'ha2;
        dut.edid[83] = 8'h00;
        dut.edid[89] = 8'h1e;

        sum = 0;
        for (i = 0; i < 127; i = i + 1)
            sum = sum + dut.edid[i];
        dut.edid[127] = -sum;
        dut.checksum = 0;
        dut.divider = 67;
        dut.state = 8;

        for (i = 0; i < 16; i = i + 1) begin
            repeat (68) @(posedge clk);
            #1;
            if (mode_valid) begin
                if (h_active != 800 || h_total != 1056 ||
                    h_sync_start != 840 || h_sync_end != 968 ||
                    v_active != 600 || v_total != 628 ||
                    v_sync_start != 601 || v_sync_end != 605 ||
                    !h_sync_positive || !v_sync_positive ||
                    pll_idsel != 59 || pll_fbsel != 27) begin
                    $display("EDID mode selection failed");
                    $fatal(1);
                end
                $display("EDID selection passed: standard 800x600 over unsupported 720p DTD");
                $finish;
            end
        end
        $fatal(1, "EDID mode selection timed out");
    end
endmodule

`default_nettype wire
