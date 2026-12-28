SIM ?= icarus
TOPLEVEL_LANG ?= verilog
VERILOG_SOURCES = $(PWD)/../../src/host_if.v \
                  $(PWD)/../../src/spi_target.v \
                  $(PWD)/../../src/sync2.v
COCOTB_TOPLEVEL = host_if
COCOTB_TEST_MODULES = test_host_if
include $(shell cocotb-config --makefiles)/Makefile.sim