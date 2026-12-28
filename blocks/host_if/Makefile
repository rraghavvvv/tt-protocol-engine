SIM ?= icarus
TOPLEVEL_LANG ?= verilog
VERILOG_SOURCES = $(PWD)/host_if.v \
                  $(PWD)/../spi_target/spi_target.v \
                  $(PWD)/../sync2/sync2.v
COCOTB_TOPLEVEL = host_if
COCOTB_TEST_MODULES = test_host_if
include $(shell cocotb-config --makefiles)/Makefile.sim