SIM ?= icarus
TOPLEVEL_LANG ?= verilog
VERILOG_SOURCES = $(PWD)/core_v0.v $(PWD)/program_rom.v \
                  $(PWD)/../clk_div/clk_div.v \
                  $(PWD)/../program_counter/program_counter.v
COCOTB_TOPLEVEL = core_v0
COCOTB_TEST_MODULES = test_core_v0
include $(shell cocotb-config --makefiles)/Makefile.sim