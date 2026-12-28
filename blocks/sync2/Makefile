SIM ?= icarus
TOPLEVEL_LANG ?= verilog
VERILOG_SOURCES = $(PWD)/../../src/sync2.v
COCOTB_TOPLEVEL = sync2
COCOTB_TEST_MODULES = test_sync2
COMPILE_ARGS += -Psync2.WIDTH=8
include $(shell cocotb-config --makefiles)/Makefile.sim