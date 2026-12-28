SIM ?= icarus
TOPLEVEL_LANG ?= verilog
VERILOG_SOURCES = $(PWD)/../../src/core.v \
                  $(PWD)/../../src/host_if.v \
                  $(PWD)/../../src/spi_target.v \
                  $(PWD)/../../src/sync2.v \
                  $(PWD)/../../src/prog_mem.v \
                  $(PWD)/../../src/state_machine.v \
                  $(PWD)/../../src/clk_div.v \
                  $(PWD)/../../src/delay_counter.v \
                  $(PWD)/../../src/program_counter.v \
                  $(PWD)/../../src/output_shift.v \
                  $(PWD)/../../src/input_shift.v \
                  $(PWD)/../../src/fifo.v
COCOTB_TOPLEVEL = core
COCOTB_TEST_MODULES = test_core
include $(shell cocotb-config --makefiles)/Makefile.sim