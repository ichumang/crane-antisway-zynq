# Build, tests and simulation of the public part of the project.
# `make all` runs everything CI runs and fails on the first failing step.

CC      ?= gcc
PYTHON  ?= python3
GHDL    ?= ghdl
BUILD   := build
INC     := -Ifirmware/include -Ifirmware/tests -Ifirmware/host
WARN    := -Wall -Wextra -Wpedantic -Wconversion -Wsign-conversion -Wshadow \
           -Wstrict-prototypes -Wmissing-prototypes -Wcast-qual -Werror
FW_SRC  := $(wildcard firmware/src/*.c)
TEST_SRC:= $(wildcard firmware/tests/*.c)
GHDLFLAGS := --std=08 --workdir=$(BUILD)/hw
VHDL_RTL := hw/rtl/quad_decoder.vhd hw/rtl/dac_spi_tx.vhd hw/rtl/crane_io.vhd
VHDL_SIM := hw/sim/ad5662_model.vhd hw/sim/tb_crane_io.vhd

.PHONY: all fw-test proto-lib hw-sim py-test lint coverage monitoring trace clean

all: fw-test hw-sim py-test lint coverage monitoring trace

# firmware unit tests with AddressSanitizer + UBSan
fw-test:
	mkdir -p $(BUILD)
	$(CC) -std=c99 -O1 -g $(WARN) -fsanitize=address,undefined -fno-sanitize-recover=all \
	  $(INC) $(FW_SRC) $(TEST_SRC) -lm -o $(BUILD)/fw_tests
	./$(BUILD)/fw_tests > $(BUILD)/fw_tests.log; s=$$?; tail -1 $(BUILD)/fw_tests.log; exit $$s

# the firmware's protocol code as a library for the host tests
proto-lib:
	mkdir -p $(BUILD)
	$(CC) -std=c99 -O2 -fPIC -shared $(WARN) -Ifirmware/include -Ifirmware/host firmware/src/proto.c \
	  firmware/src/fx.c firmware/host/proto_shim.c -o $(BUILD)/libcrane_proto.so

hw-sim:
	mkdir -p $(BUILD)/hw
	$(GHDL) -a $(GHDLFLAGS) $(VHDL_RTL) $(VHDL_SIM)
	$(GHDL) -r $(GHDLFLAGS) tb_crane_io > $(BUILD)/hw/tb_crane_io.log; s=$$?; tail -1 $(BUILD)/hw/tb_crane_io.log; exit $$s
	$(PYTHON) hw/sim/mutation_check.py > $(BUILD)/hw/mutation.log; s=$$?; tail -1 $(BUILD)/hw/mutation.log; exit $$s

py-test: proto-lib
	cd python && $(PYTHON) -m pytest -q tests --junitxml=../$(BUILD)/pytest.xml

lint:
	cppcheck --enable=warning,style,performance,portability --std=c99 --error-exitcode=1 \
	  --inline-suppr --quiet $(INC) firmware/src firmware/host

# line/branch coverage of firmware/src from the C unit tests and the host protocol tests
COV     := $(BUILD)/cov
COV_FW  := $(patsubst firmware/src/%.c,$(COV)/%.o,$(FW_SRC))
COV_TST := $(patsubst firmware/tests/%.c,$(COV)/%.o,$(TEST_SRC))

$(COV)/%.o: firmware/src/%.c
	@mkdir -p $(@D)
	$(CC) -std=c99 -O0 -fPIC --coverage $(INC) -c $< -o $@
$(COV)/%.o: firmware/tests/%.c
	@mkdir -p $(@D)
	$(CC) -std=c99 -O0 -fPIC --coverage $(INC) -c $< -o $@
$(COV)/%.o: firmware/host/%.c
	@mkdir -p $(@D)
	$(CC) -std=c99 -O0 -fPIC --coverage $(INC) -c $< -o $@

coverage: $(COV_FW) $(COV_TST) $(COV)/proto_shim.o
	find $(COV) -name '*.gcda' -delete
	$(CC) --coverage $(COV_FW) $(COV_TST) -lm -o $(COV)/fw_tests_cov
	$(CC) --coverage -shared $(COV)/proto.o $(COV)/fx.o $(COV)/proto_shim.o -o $(COV)/libcrane_proto_cov.so
	$(COV)/fw_tests_cov > /dev/null
	cd python && CRANE_PROTO_LIB=../$(COV)/libcrane_proto_cov.so CRANE_TRACE=../$(COV)/py_trace.json \
	  $(PYTHON) -m pytest -q -p no:cacheprovider tests/test_protocol.py > ../$(COV)/pytest.log
	gcovr -r . --object-directory $(COV) --filter firmware/src/ \
	  --txt $(BUILD)/coverage.txt --json-summary $(BUILD)/coverage.json --print-summary

# condition-monitoring study from the published feature vectors (data/)
monitoring:
	$(PYTHON) python/scripts/condition_monitoring.py report

trace:
	$(PYTHON) tools/trace.py --public

clean:
	rm -rf $(BUILD)
