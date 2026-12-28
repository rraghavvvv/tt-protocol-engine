SIM ?= icarus
TOPLEVEL_LANG ?= verilog
VERILOG_SOURCES = $(PWD)/core.v \
                  $(PWD)/../host_if/host_if.v \
                  $(PWD)/../spi_target/spi_target.v \
                  $(PWD)/../sync2/sync2.v \
                  $(PWD)/../prog_mem/prog_mem.v \
                  $(PWD)/../state_machine/state_machine.v \
                  $(PWD)/../clk_div/clk_div.v \
                  $(PWD)/../delay_counter/delay_counter.v \
                  $(PWD)/../program_counter/program_counter.v \
                  $(PWD)/../output_shift/output_shift.v \
                  $(PWD)/../input_shift/input_shift.v \
                  $(PWD)/../fifo/fifo.v
COCOTB_TOPLEVEL = core
COCOTB_TEST_MODULES = test_core
include $(shell cocotb-config --makefiles)/Makefile.sim