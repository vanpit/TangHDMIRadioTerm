create_clock -name clk -period 37.037 [get_ports {clk}] -add
create_clock -name pixel_clk -period 13.468 [get_nets {pixel_clk}] -add
create_generated_clock -name memory_clk -source [get_ports {clk}] -master_clock clk -divide_by 1 [get_nets {memory_clk}]

set_clock_groups -asynchronous -group [get_clocks {clk memory_clk}] -group [get_clocks {pixel_clk}]

report_timing -setup -max_paths 25 -max_common_paths 1
report_timing -hold -max_paths 25 -max_common_paths 1
report_timing -setup -from_clock [get_clocks {clk}] -to_clock [get_clocks {memory_clk}] -max_paths 1000
report_timing -hold -from_clock [get_clocks {clk}] -to_clock [get_clocks {memory_clk}] -max_paths 1000
report_timing -setup -from_clock [get_clocks {memory_clk}] -to_clock [get_clocks {clk}] -max_paths 1000
report_timing -hold -from_clock [get_clocks {memory_clk}] -to_clock [get_clocks {clk}] -max_paths 1000
