`default_nettype none

module main_text_memory(
    input wire clk,
    input wire callsign_write_enable,
    input wire frequency_write_enable,
    input wire alert_write_enable,
    input wire [3:0] write_address,
    input wire [7:0] callsign_write_data,
    input wire [7:0] callsign_color_write_data,
    input wire [7:0] frequency_write_data,
    input wire [7:0] alert_write_data,
    input wire [3:0] callsign_read_address,
    input wire [3:0] frequency_read_address,
    input wire [3:0] alert_read_address,
    output wire [7:0] callsign_read_data,
    output wire [7:0] callsign_color_read_data,
    output wire [7:0] frequency_read_data,
    output wire [7:0] alert_read_data
);
    wire [3:0] callsign_low;
    wire [3:0] callsign_high;
    wire [3:0] callsign_color_low;
    wire [3:0] callsign_color_high;
    wire [3:0] frequency_low;
    wire [3:0] frequency_high;
    wire [3:0] alert_low;
    wire [3:0] alert_high;

    RAM16SDP4 callsign_low_mem (
        .DO(callsign_low), .DI(callsign_write_data[3:0]),
        .WAD(write_address), .RAD(callsign_read_address),
        .WRE(callsign_write_enable), .CLK(clk)
    );
    RAM16SDP4 callsign_high_mem (
        .DO(callsign_high), .DI(callsign_write_data[7:4]),
        .WAD(write_address), .RAD(callsign_read_address),
        .WRE(callsign_write_enable), .CLK(clk)
    );
    RAM16SDP4 callsign_color_low_mem (
        .DO(callsign_color_low), .DI(callsign_color_write_data[3:0]),
        .WAD(write_address), .RAD(callsign_read_address),
        .WRE(callsign_write_enable), .CLK(clk)
    );
    RAM16SDP4 callsign_color_high_mem (
        .DO(callsign_color_high), .DI(callsign_color_write_data[7:4]),
        .WAD(write_address), .RAD(callsign_read_address),
        .WRE(callsign_write_enable), .CLK(clk)
    );
    RAM16SDP4 frequency_low_mem (
        .DO(frequency_low), .DI(frequency_write_data[3:0]),
        .WAD(write_address), .RAD(frequency_read_address),
        .WRE(frequency_write_enable), .CLK(clk)
    );
    RAM16SDP4 frequency_high_mem (
        .DO(frequency_high), .DI(frequency_write_data[7:4]),
        .WAD(write_address), .RAD(frequency_read_address),
        .WRE(frequency_write_enable), .CLK(clk)
    );
    RAM16SDP4 alert_low_mem (
        .DO(alert_low), .DI(alert_write_data[3:0]),
        .WAD(write_address), .RAD(alert_read_address),
        .WRE(alert_write_enable), .CLK(clk)
    );
    RAM16SDP4 alert_high_mem (
        .DO(alert_high), .DI(alert_write_data[7:4]),
        .WAD(write_address), .RAD(alert_read_address),
        .WRE(alert_write_enable), .CLK(clk)
    );

    assign callsign_read_data = {callsign_high, callsign_low};
    assign callsign_color_read_data = {callsign_color_high, callsign_color_low};
    assign frequency_read_data = {frequency_high, frequency_low};
    assign alert_read_data = {alert_high, alert_low};
endmodule

`default_nettype wire
