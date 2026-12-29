# Verilator simulator for the Exidy Sorcerer MiSTer core: the whole emu (../Sorcerer.sv + ../rtl/sorcerer.v)
# with sim_stubs.sv in place of pll, hps_io and the VHDL T80s (t80sv instead).
#   make            build obj_dir/Vsim_top
#   make roms       copy the MAME 'sorcerer' ROMs into roms/ (not in git)
TOP  = sim_top
MDIR = obj_dir
EMU  = ../Sorcerer.sv
EXE  = $(MDIR)/V$(TOP)
V_SRC = sim_top.sv sim_stubs.sv $(EMU) ../rtl/sorcerer.v ../rtl/gen_uart.v ../rtl/dpram.sv ../rtl/disk_buf_ram.sv ../rtl/tape_ddr_buf.sv ../rtl/sorc_snap.sv ../rtl/sorc_wav.sv ../rtl/sorc_tapefile.sv ../rtl/sorc_tape_overlay.sv ../rtl/sorc_tape_hdr.sv ../sys/video_mixer.sv ../sys/scandoubler.v ../sys/hq2x.sv ../sys/gamma_corr.sv ../sys/video_freezer.sv ../sys/video_freak.sv ../sys/math.sv t80sv/t80sv_all.sv

V_FLAGS = -DVERILATOR -Wno-PROCASSWIRE +incdir+. +incdir+.. +incdir+../rtl --cc --exe --build -j 0 --Mdir $(MDIR) --top-module $(TOP) --no-timing \
	-Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN \
	--x-assign fast --x-initial fast --noassert -O3 \
	-CFLAGS "-O2 -std=c++17" -LDFLAGS "-lz" $(EXTRA)

all: $(EXE)

$(EXE): $(V_SRC) ../sys/emu_ports.vh sim_main.cpp build_id.v Makefile
	verilator $(V_FLAGS) $(V_SRC) sim_main.cpp

build_id.v:
	echo '`define BUILD_DATE "sim"' > $@

ROMSRC ?= $(HOME)/dev2/future_computer_cores/Exidy_Sorcerer/emulators/liaquay_sorcerer-1.30/unpacked/roms
roms:
	mkdir -p roms && cp $(ROMSRC)/exmo1-1.dat $(ROMSRC)/exmo1-2.dat $(ROMSRC)/exchr-1.dat $(ROMSRC)/bruce.dat roms/

clean:
	rm -rf obj_dir obj_nowav build_id.v
