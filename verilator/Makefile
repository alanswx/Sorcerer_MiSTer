# Verilator simulator for the Exidy Sorcerer MiSTer core: the whole emu (../Sorcerer.sv + ../rtl/sorcerer.v)
# with sim_stubs.sv in place of pll, hps_io and the VHDL T80s (t80sv instead).
#   make            build obj_dir/Vsim_top
#   make roms       copy the MAME 'sorcerer' ROMs into roms/ (not in git)
#   make NOWAV=1    build obj_nowav/Vsim_top with the WAV loader stubbed out (it runs every clk_sys
#                   cycle and costs ~60% of the simulation time even when idle)
TOP  = sim_top
ifeq ($(NOWAV),1)
MDIR = obj_nowav
EMU  = $(MDIR)/Sorcerer_nowav.sv
else
MDIR = obj_dir
EMU  = ../Sorcerer.sv
endif
EXE  = $(MDIR)/V$(TOP)
V_SRC = sim_top.sv sim_stubs.sv $(EMU) ../rtl/sorcerer.v ../rtl/gen_uart.v ../rtl/dpram.sv t80sv/t80sv_all.sv

V_FLAGS = +incdir+. +incdir+../rtl --cc --exe --build -j 0 --Mdir $(MDIR) --top-module $(TOP) --no-timing \
	-Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN \
	--x-assign fast --x-initial fast --noassert -O3 \
	-CFLAGS "-O2 -std=c++17" -LDFLAGS "-lz"

all: $(EXE)

$(EXE): $(V_SRC) sim_main.cpp build_id.v Makefile
	verilator $(V_FLAGS) $(V_SRC) sim_main.cpp

obj_nowav/Sorcerer_nowav.sv: ../Sorcerer.sv
	mkdir -p obj_nowav
	awk '/^module wav_uart_loader/{exit} {print}' $< > $@
	printf 'module wav_uart_loader(input CLK, RESET, DL, DL_WE, input [7:0] DL_DATA,\n  output RX_ACTIVE, RX_BIT, HIGH_BAUD, ACTIVE, ERROR);\nassign {RX_ACTIVE,RX_BIT,HIGH_BAUD,ACTIVE,ERROR} = 5\x27b01000;\nendmodule\n' >> $@

build_id.v:
	echo '`define BUILD_DATE "sim"' > $@

ROMSRC ?= $(HOME)/dev2/future_computer_cores/Exidy_Sorcerer/emulators/liaquay_sorcerer-1.30/unpacked/roms
roms:
	mkdir -p roms && cp $(ROMSRC)/exmo1-1.dat $(ROMSRC)/exmo1-2.dat $(ROMSRC)/exchr-1.dat $(ROMSRC)/bruce.dat roms/

clean:
	rm -rf obj_dir obj_nowav build_id.v
