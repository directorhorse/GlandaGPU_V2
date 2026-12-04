RTL := $(wildcard rtl/*.v)
.PHONY: test check
check:
	iverilog -g2005 -Wall -s glanda_v2 -t null $(RTL)
test: check
	mkdir -p build
	iverilog -g2012 -s hdmi_video_tb -o build/hdmi_video_tb rtl/glanda_hdmi_video.v sim/hdmi_video_tb.sv
	vvp build/hdmi_video_tb
	iverilog -g2012 -s adv7511_tb -o build/adv7511_tb rtl/glanda_adv7511_init.v sim/adv7511_tb.sv
	vvp build/adv7511_tb
	iverilog -g2012 -s glanda_v2_tb -o build/glanda_v2_tb $(RTL) sim/glanda_v2_tb.sv
	vvp build/glanda_v2_tb
