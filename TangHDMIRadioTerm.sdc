create_clock -name clk -period 37.037 [get_ports {clk}] -add
create_clock -name pixel_clk -period 13.468 [get_nets {pixel_clk}] -add
create_clock -name memory_clk -period 37.037 [get_nets {memory_clk}] -add

set_clock_groups -asynchronous -group [get_clocks {clk memory_clk}] -group [get_clocks {pixel_clk}]
