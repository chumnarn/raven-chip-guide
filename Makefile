# ============================================================
# Makefile — Raven on IHP SG13G2 via LibreLane
# ============================================================
# วิธีใช้:
#   make help         — แสดงคำสั่งทั้งหมด
#   make setup        — เตรียม env (PDK, deps)
#   make picorv32     — clone PicoRV32 RTL
#   make lint         — Verilator lint
#   make sim          — RTL simulation (iverilog)
#   make harden       — run LibreLane
#   make signoff      — DRC/LVS/Antenna
#   make gl-sim       — gate-level sim
#   make clean        — ลบ runs/ และ artifacts
# ============================================================

# ----- Configuration -----
PDK          := ihp-sg13g2
PDK_ROOT     ?= $(HOME)/pdk/IHP-Open-PDK
LIBRELANE    ?= librelane
TOP          := raven
CONFIG       := config.yaml
RUN_TAG      ?= $(shell date +%Y%m%d-%H%M%S)
RUN_DIR      := runs/$(RUN_TAG)
LAST_RUN     := $(shell ls -td runs/RUN_* 2>/dev/null | head -1)

# ----- Colors -----
GREEN  := \033[0;32m
YELLOW := \033[0;33m
RED    := \033[0;31m
RESET  := \033[0m

.PHONY: help setup picorv32 lint sim harden resume signoff gl-sim \
        gui-openroad gui-klayout clean distclean

help:                 ## Show this help
	@echo "$(GREEN)=== Raven on IHP SG13G2 — Makefile ===$(RESET)"
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
		| awk 'BEGIN {FS = ":.*?## "}; {printf "  $(YELLOW)%-15s$(RESET) %s\n", $$1, $$2}'

# ----- 1. Environment Setup -----
setup:                ## Configure environment variables
	@echo "$(GREEN)>> Setting up environment for $(PDK)$(RESET)"
	@test -d "$(PDK_ROOT)" || (echo "$(RED)ERROR: PDK_ROOT=$(PDK_ROOT) not found$(RESET)" && exit 1)
	@echo "export PDK=$(PDK)"                  >> ~/.bashrc
	@echo "export PDK_ROOT=$(PDK_ROOT)"        >> ~/.bashrc
	@echo "export KLAYOUT_PATH=\"\$$HOME/.klayout:\$$PDK_ROOT/\$$PDK/libs.tech/klayout\"" >> ~/.bashrc
	@echo "export KLAYOUT_HOME=\$$HOME/.klayout" >> ~/.bashrc
	@echo "$(GREEN)>> Done. Run: source ~/.bashrc$(RESET)"

# ----- 2. Fetch PicoRV32 / PicoSoC -----
picorv32:             ## Clone PicoRV32 source
	@if [ ! -d src/picorv32 ]; then \
		echo "$(GREEN)>> Cloning picorv32...$(RESET)"; \
		mkdir -p src; \
		cd src && git clone --depth=1 https://github.com/cliffordwolf/picorv32.git; \
	else \
		echo "$(YELLOW)>> src/picorv32 already exists$(RESET)"; \
	fi

# ----- 3. Lint -----
lint:                 ## Run Verilator lint
	@echo "$(GREEN)>> Verilator lint...$(RESET)"
	verilator --lint-only -Wall -Wno-fatal --top-module $(TOP) \
		src/$(TOP).v src/picorv32/picorv32.v src/picorv32/picosoc.v \
		src/picorv32/spimemio.v src/picorv32/simpleuart.v \
		src/picorv32/spiflash.v src/clock_gen.v src/rc_osc_100k.v \
		src/rst_sync.v src/gpio_ctrl.v src/sar_adc.v src/r2r_dac.v \
		src/analog_cmp.v src/ot_alarm.v

# ----- 4. RTL simulation -----
sim:                  ## Run RTL simulation (iverilog)
	@if [ ! -d verilog ]; then \
		echo "$(RED)>> verilog/ testbench not found. Clone from efabless/raven-picorv32$(RESET)"; \
		exit 1; \
	fi
	@cd verilog && make

# ----- 5. Harden (LibreLane) -----
harden:               ## Run full LibreLane flow
	@echo "$(GREEN)>> Starting LibreLane hardening...$(RESET)"
	$(LIBRELANE) --pdk $(PDK) $(CONFIG)

resume:               ## Resume from last run (interactive)
	@if [ -z "$(LAST_RUN)" ]; then \
		echo "$(RED)>> No previous run found in runs/$(RESET)"; \
		exit 1; \
	fi
	@echo "$(GREEN)>> Resuming last run: $(LAST_RUN)$(RESET)"
	$(LIBRELANE) --pdk $(PDK) $(CONFIG) --last-run

# ----- 6. Sign-off -----
signoff:              ## Run DRC/LVS/Antenna on last run
	@if [ -z "$(LAST_RUN)" ]; then \
		echo "$(RED)>> No previous run found$(RESET)"; \
		exit 1; \
	fi
	@echo "$(GREEN)>> Re-running sign-off stages...$(RESET)"
	$(LIBRELANE) --pdk $(PDK) $(CONFIG) --last-run --from-klayout-drc
	@echo ""
	@echo "$(GREEN)>> DRC report:$(RESET)"
	@cat $(LAST_RUN)/06_final/klayout_drc/*.rpt 2>/dev/null | head -50
	@echo ""
	@echo "$(GREEN)>> LVS report:$(RESET)"
	@cat $(LAST_RUN)/06_final/lvs/*.lvs.rpt 2>/dev/null | head -50
	@echo ""
	@echo "$(GREEN)>> Antenna report:$(RESET)"
	@cat $(LAST_RUN)/06_final/klayout_drc/antenna*.rpt 2>/dev/null | head -20

# ----- 7. Gate-Level Simulation -----
gl-sim:               ## Run gate-level simulation
	@if [ -z "$(LAST_RUN)" ]; then \
		echo "$(RED)>> No previous run found$(RESET)"; \
		exit 1; \
	fi
	@NETLIST=$$(ls $(LAST_RUN)/06_final/netlist/$(TOP).nl.v 2>/dev/null || \
	            ls $(LAST_RUN)/06_final/netlist/$(TOP).pnl.v); \
	 SDF=$$(ls $(LAST_RUN)/06_final/sdf/$(TOP).sdf 2>/dev/null); \
	 echo "$(GREEN)>> Gate-level sim with $$NETLIST$(RESET)"; \
	 cd test && \
	 cp ../$$NETLIST gate_level_netlist.v && \
	 cp ../$$SDF     gate_level.sdf && \
	 make -B GATES=yes

# ----- 8. GUI -----
gui-openroad:         ## Open design in OpenROAD GUI
	@$(LIBRELANE) --pdk $(PDK) $(CONFIG) --last-run --flow OpenInOpenROAD

gui-klayout:          ## Open GDS in KLayout
	@$(LIBRELANE) --pdk $(PDK) $(CONFIG) --last-run --flow OpenInKLayout

# ----- 9. Cleanup -----
clean:                ## Remove last run
	@if [ -n "$(LAST_RUN)" ]; then \
		rm -rf $(LAST_RUN); \
		echo "$(YELLOW)>> Removed $(LAST_RUN)$(RESET)"; \
	else \
		echo "$(YELLOW)>> No runs to clean$(RESET)"; \
	fi

distclean:            ## Remove all runs + logs
	@rm -rf runs/ logs/ *.log
	@echo "$(YELLOW)>> Cleaned runs/ and logs/$(RESET)"
