create_clock -name sys_clk -period 20.000 [get_ports sys_clk]
derive_clock_uncertainty
set_false_path -from [get_ports {sys_rst_n key[*]}]
# I/O budgets relative to sys_clk. The control FSM places AD/DAC rising
# edges 12 cycles before and 13 cycles after the data strobe. Restrict
# every FPGA I/O leg to 20 ns, far below either edge separation.
set_max_delay 20 -from [get_ports {ad_data[*]}] -to [get_clocks sys_clk]
set_min_delay 0 -from [get_ports {ad_data[*]}] -to [get_clocks sys_clk]
set_max_delay 20 -from [get_clocks sys_clk] -to [get_ports {ad_clk dac_clk dac_data[*]}]
set_min_delay 0 -from [get_clocks sys_clk] -to [get_ports {ad_clk dac_clk dac_data[*]}]
set_false_path -from [get_ports {ctp_sda ctp_int}]
set_max_delay 15 -from [get_clocks sys_clk] -to [get_ports {tft_* rgb_tft[*] hsync vsync ctp_*}]
set_min_delay 0 -from [get_clocks sys_clk] -to [get_ports {tft_* rgb_tft[*] hsync vsync ctp_*}]
