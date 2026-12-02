# openXC7 recon flow for mega65-core on the QMTech Wukong (xc7a100t).
# Modeled on wukong-hdmi/openXC7.mk. UberDDR3 is replaced by a stub.
#
# Targets:
#   make import       - ghdl -i all VHDL into the work library
#   make analyze      - ghdl -m container (dependency-ordered analysis)
#   make container.json - full synthesis (ghdl elaborate + verilog + synth_xilinx)
#   make sub-<entity> - synthesize a single VHDL entity standalone (e.g. sub-gs4510)

FAMILY  = artix7
PART    = xc7a100tfgg676-2
TOP     = container

SRC      = ..
VHDL_LST = vhdl.lst
VLOG_LST = verilog.lst

# mega65-core is VHDL-93-era code ('release' as enum literal etc. breaks --std=08)
# components-only unisim: instances stay blackboxes for synth_xilinx/nextpnr
UNISIM_VCOMP = /opt/Xilinx/Vivado/2023.2/data/vhdl/src/unisims/unisim_VCOMP.vhd
UNISIM_DIR = unisim
XPM_VCOMP  = /opt/Xilinx/Vivado/2023.2/data/ip/xpm/xpm_VCOMP.vhd
XPM_CDC_SV = /opt/Xilinx/Vivado/2023.2/data/ip/xpm/xpm_cdc/hdl/xpm_cdc.sv
GHDL_FLAGS = --std=93 -fsynopsys -frelaxed --workdir=work -P$(UNISIM_DIR) -Pxpm
# unisim/xpm units must stay blackboxes at synthesis time
GHDL_SYNTH_EXTRA = --vendor-library=unisim --vendor-library=xpm

VHDL_FILES = $(addprefix $(SRC)/,$(shell cat $(VHDL_LST)))
VLOG_FILES = $(addprefix $(SRC)/,$(shell cat $(VLOG_LST))) \
	$(SRC)/src/verilog/ddr3_top_wukong.v \
	$(SRC)/src/verilog/ddr3_controller.v \
	$(SRC)/src/verilog/ddr3_phy.v

# Legacy fork-flow PnR: nextpnr-xilinx was deleted 2026-08-20. This Makefile
# is now synthesis-only (container.json); PnR runs via
# himbaechel-wukong/mega65/build.sh (nextpnr-himbaechel, --device).
#CHIPDB ?= ../../nextpnr-xilinx/chipdb
#NEXTPNR ?= ../../nextpnr-xilinx/build/nextpnr-xilinx

# v30: patched local yosys (H45 fix: xilinx_dsp out_dffe must not absorb
# nonzero sync-load constants as RSTM/RSTP) + matching ghdl plugin build.
# Override with YOSYS=yosys GHDL_PLUGIN=ghdl to fall back to system 0.66.
YOSYS ?= ../../yosys/build/yosys
GHDL_PLUGIN ?= ../../ghdl-yosys-plugin/ghdl.so
# openxc7/prjxray-db sparse clone (artix7 only), newer than the
# prjxray-db-openxc7 system package at /usr/share/xray/database.
PRJXRAY_DB_DIR ?= ../../prjxray-db
XDC = $(SRC)/src/vhdl/wukong.xdc

.PHONY: all import analyze
all: container.json

work:
	mkdir -p work

xpm/xpm-obj93.cf: $(XPM_VCOMP)
	mkdir -p xpm
	ghdl -a --std=93 -frelaxed --work=xpm --workdir=xpm $(XPM_VCOMP)

unisim/unisim-obj93.cf: $(UNISIM_VCOMP)
	mkdir -p unisim
	ghdl -a --std=93 -frelaxed --work=unisim --workdir=unisim $(UNISIM_VCOMP)

import: | work xpm/xpm-obj93.cf unisim/unisim-obj93.cf
	ghdl -i $(GHDL_FLAGS) $(VHDL_FILES)

# The UART entities are consumed only by Verilog (monitor_ctrl), so they are
# not in container's VHDL dependency cone and need their own -m/-import passes.
EXTRA_TOPS = uart_rx_buffered uart_tx_ctrl

analyze: import
	ghdl -m $(GHDL_FLAGS) $(TOP)
	for t in $(EXTRA_TOPS); do ghdl -m $(GHDL_FLAGS) $$t || exit 1; done

# Full-core synthesis. VHDL is elaborated from the pre-analyzed work library;
# Verilog is read separately and linked by name at synth_xilinx time.
# Order-only dep: analyze re-runs each time (phony) but an existing
# container.json is not clobbered by it — delete the json to force re-synth.
# lutram_s_map.v techmap: REQUIRED (H46). Retirement attempted for v31 after
# the H44 WE-per-SLICEM placer fix made it router-safe to drop — but v31
# (native RAM128/256X1S, routes clean) HANGS IN DDR3 CALIBRATION with no
# video on hardware, while the identical flow with techmap (v30) works.
# No techmap-less build ever worked on the board (v28 was never flashed);
# himbaechel's native S-variant packing appears functionally broken on hw.
# Keep the techmap until H46 is root-caused upstream.
# ABC9_D (ps, optional): ABC delay target. Without it ABC maps the whole
# flattened design against one global depth (the CPU's), and area recovery
# lets 81 MHz pixel-domain logic grow to that depth. A delay target alone
# does not help (ABC falls back to the global best when it cannot be met).
# ABC_SPLIT (optional): module name patterns kept as separate modules
# through synth_xilinx, so ABC maps each against its own depth; flattened
# afterwards. Modules must not drive 'Z' onto shared buses (tribuf -merge
# only sees what is flattened), so viciv cannot be split.
container.json: | analyze
	$(YOSYS) -m $(GHDL_PLUGIN) -p " \
	  read_verilog xpm_cdc_impl.v; \
	  read_verilog -I$(SRC)/src/verilog $(VLOG_FILES); \
	  ghdl $(GHDL_FLAGS) $(GHDL_SYNTH_EXTRA) $(TOP); \
	  ghdl $(GHDL_FLAGS) $(GHDL_SYNTH_EXTRA) uart_rx_buffered; \
	  ghdl $(GHDL_FLAGS) $(GHDL_SYNTH_EXTRA) uart_tx_ctrl; \
	  hierarchy -top $(TOP); \
	  $(if $(ABC_SPLIT),setattr -mod -set keep_hierarchy 1 $(ABC_SPLIT);) \
	  flatten; \
	  tribuf -merge -logic; \
	  $(if $(ABC9_D),scratchpad -set abc9.D $(ABC9_D);) \
	  synth_xilinx -arch xc7 -flatten -abc9 -top $(TOP); \
	  delete t:\$$print; \
	  delete t:\$$scopeinfo; \
	  techmap -map lutram_s_map.v; \
	  setattr -mod -unset keep_hierarchy; \
	  setattr -unset keep_hierarchy; \
	  flatten; \
	  setundef -zero; \
	  opt_clean; \
	  write_json $@" 2>&1 | tee synth-container.log

# Standalone synthesis of one VHDL entity: make sub-gs4510
sub-%: analyze
	$(YOSYS) -m $(GHDL_PLUGIN) -p " \
	  read_verilog xpm_cdc_impl.v; \
	  read_verilog -I$(SRC)/src/verilog $(VLOG_FILES); \
	  ghdl $(GHDL_FLAGS) $(GHDL_SYNTH_EXTRA) $*; \
	  synth_xilinx -arch xc7 -top $*; \
	  stat" 2>&1 | tee synth-$*.log

# chipdb was exported for the -1 speed grade; grade only matters for timing,
# which openXC7 nextpnr models coarsely anyway
CHIPDB_BIN = $(CHIPDB)/xc7a100tfgg676-1.bin

# NEXTPNR_EXTRA: e.g. --placer sa (HeAP went silent for 3h+ on this design)
NEXTPNR_EXTRA ?=

container.fasm: container.json
	$(NEXTPNR) --chipdb $(CHIPDB_BIN) --xdc $(XDC) --json $< \
	  --freq 40 --timing-allow-fail $(NEXTPNR_EXTRA) --fasm $@ 2>&1 | tee pnr-container.log

container.frames: container.fasm
	fasm2frames --part $(PART) --db-root $(PRJXRAY_DB_DIR)/$(FAMILY) $< > $@

container.bit: container.frames
	xc7frames2bit --part_file $(PRJXRAY_DB_DIR)/$(FAMILY)/$(PART)/part.yaml \
	  --part_name $(PART) --frm_file $< --output_file $@

.PHONY: clean
clean:
	rm -rf work *.json *.fasm *.frames *.bit *.log
