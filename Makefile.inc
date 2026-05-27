###############################################################################
# Makefile.inc - Shared FPGA Build System for SMU Projects
#
# Include from project Makefile AFTER setting INFRA_DIR:
#
#   INFRA_DIR ?= E:/fpga_build
#   include $(INFRA_DIR)/Makefile.inc
#
# Project config goes in config.mk (auto-loaded here).
# Local tool path overrides go in config.local.mk (not committed to git).
#
# Canonical workflow:
#   make info                        - Show resolved configuration
#   make check                       - Validate tool paths and config
#   make build [TOOL=libero|vivado]  - Full build (default TOOL=libero)
#   make project [TOOL=...]          - Create/refresh project only
#   make program [TOOL=...]          - Program device
#   make open    [TOOL=...]          - Open tool GUI
#   make sim [SIM_LEVEL=quick|fault|full] [SIM_MODE=-c]
#   make commit [MSG='...'] / tag / push
###############################################################################

#=============================================================================
# INFRA_DIR: trust what the project Makefile set; don't override with abspath
# (GNU Make 3.81 MinGW abspath treats Windows paths as relative)
# ROOT_DIR: computed here from current working directory
#=============================================================================
ROOT_DIR     := $(abspath .)

# INFRA_DIR was already set by project Makefile via ?=; keep it as-is
# Normalize: strip trailing slash if any
INFRA_DIR    := $(patsubst %/,%,$(INFRA_DIR))

#=============================================================================
# Load project-specific configuration
# config.mk:       per-project settings (TOP_MODULE, VERSION, etc.) — committed
# config.local.mk: local tool path overrides                          — NOT committed
#=============================================================================
-include config.mk
-include config.local.mk

#=============================================================================
# Defaults for optional project vars (fallback if config.mk not present)
#=============================================================================
PRJ_NAME     ?= SMU_FPGA_Project
TOP_TB       ?= tb
SIM_MODE     ?= -gui
SIM_LEVEL    ?= full
CAN_CORE     ?= lx06
NUM_MULTI_PASSES ?= 1
GIT_BRANCH   ?= master
GIT_REMOTE   ?= gitlab

VERSION      ?= 0.1.0

# Libero device defaults (all SMU projects currently: PolarFire MPF300T FCG484)
# Override in project config.mk if target device differs
LIBERO_FAMILY   ?= PolarFire
LIBERO_DIE      ?= MPF300T
LIBERO_PACKAGE  ?= FCG484
LIBERO_SPEED    ?= STD
LIBERO_RANGE    ?= IND
LIBERO_VOLTAGE  ?= 1.0
LIBERO_IOSTD    ?= LVCMOS 3.3V

# Simulation include-dir hooks (relative names under hdl/; cannot be auto-detected)
# Set in project config.mk; auto-exported below so vsim child process sees them
PROJ_DUT_SUBMOD_INCDIRS ?=
PROJ_TB_EXTRA_INCDIRS   ?=
FOCUS_TEST              ?=

# VERSION_TAG: convert A.B.C → A.BC for git tagging (company convention)
# e.g. 0.4.2 → 0.42   (assumes B ≤ 9)
VERSION_TAG   = $(word 1,$(subst ., ,$(VERSION))).$(word 2,$(subst ., ,$(VERSION)))$(word 3,$(subst ., ,$(VERSION)))

#=============================================================================
# Tool selection — canonical workflow dispatcher
#   TOOL=libero  (default, all SMU PolarFire projects)
#   TOOL=vivado  (Xilinx, reserved for future use)
#=============================================================================
TOOL ?= libero
SUPPORTED_TOOLS := vivado libero

ifeq ($(TOOL),vivado)
  BUILD_TARGET_ALIAS   := vivado
  PROJECT_TARGET_ALIAS := vivado_synth
  PROGRAM_TARGET_ALIAS := vivado_download
  OPEN_TARGET_ALIAS    := vivado_gui
else ifeq ($(TOOL),libero)
  BUILD_TARGET_ALIAS   := libero
  PROJECT_TARGET_ALIAS := libero_project
  PROGRAM_TARGET_ALIAS := libero_download
  OPEN_TARGET_ALIAS    := libero_gui
else
  $(error Unsupported TOOL='$(TOOL)'. Supported: $(SUPPORTED_TOOLS))
endif

#=============================================================================
# Tool paths (override in config.mk or config.local.mk)
#=============================================================================
ifeq ($(OS),Windows_NT)
VIVADO_BASE  ?= D:/Xilinx/Vivado/2024.2
LIBERO_BASE  ?= D:/Microchip/Libero_SoC_v2024.1
QUESTA_BASE  ?= D:/questasim64_2021.1
SEVENZ       ?= "/c/Program Files/7-Zip/7z.exe"
else
VIVADO_BASE  ?= /opt/xilinx/Vivado
LIBERO_BASE  ?= /opt/Microchip/Libero_SoC_v2024.1
QUESTA_BASE  ?= /opt/questasim64_2021.1
SEVENZ       ?= 7z
endif

#=============================================================================
# Standard project paths
#=============================================================================
HDL_DIR       ?= $(ROOT_DIR)/hdl
IP_DIR        ?= $(ROOT_DIR)/ip
LIBERO_COMPONENT_DIR ?= $(ROOT_DIR)/component
CONSTR_DIR    ?= $(ROOT_DIR)/constraint
HDL_OUT       ?= $(ROOT_DIR)/outbin
SIM_DIR       ?= $(ROOT_DIR)/sim
BUILD_DIR     ?= $(ROOT_DIR)/.build
VIVADO_PRJ_DIR ?= $(ROOT_DIR)/prj_vivado
PRJ_LIBERO_DIR ?= $(ROOT_DIR)/prj_libero
LOG_DIR        ?= $(ROOT_DIR)/logs
export PRJ_LIBERO_DIR

SCRIPTS_DIR   = $(INFRA_DIR)/scripts
DOFILE        = $(INFRA_DIR)/sim/sim.do

LIBERO_PRJ_FILE = $(PRJ_LIBERO_DIR)/prj_libero.prjx

VIVADO        = $(VIVADO_BASE)/bin/vivado
LIBERO        = $(LIBERO_BASE)/Designer/bin/libero
FPEXPRESS     = $(LIBERO_BASE)/Designer/bin/FPExpress
VSIM          = $(QUESTA_BASE)/win64/vsim
VLOG          = $(QUESTA_BASE)/win64/vlog
VLIB          = $(QUESTA_BASE)/win64/vlib
VMAP          = $(QUESTA_BASE)/win64/vmap

#=============================================================================
# Helpers
#=============================================================================
file_exists = $(if $(or $(wildcard $(1)),$(wildcard $(1).exe),$(wildcard $(1).bat)),yes,no)

# HDL source list for display only. Tcl scripts do the authoritative scan.
ifeq ($(OS),Windows_NT)
HDL_SRC := $(wildcard $(HDL_DIR)/*.v) $(wildcard $(HDL_DIR)/*.sv) $(wildcard $(HDL_DIR)/*.svh)
else
HDL_SRC := $(filter-out %/build_info.svh %/global_defines.svh, \
             $(shell find $(HDL_DIR) \( -name "*.v" -o -name "*.sv" -o -name "*.svh" \) 2>/dev/null))
endif

#=============================================================================
# Environment exports
#=============================================================================
export VIVADO_BASE
export LIBERO_BASE
export QUESTA_BASE
export FPEXPRESS
export RDI_VERBOSE    := False
export ROOT_DIR
export INFRA_DIR
export HDL_DIR
export IP_DIR
export LIBERO_COMPONENT_DIR
export CONSTR_DIR
export HDL_OUT
export BUILD_DIR
export SIM_DIR
export SIM_LEVEL
export CAN_CORE
export VERSION
export NUM_MULTI_PASSES
export TOP_MODULE
export TOP_TB
export LIBERO_FAMILY
export LIBERO_DIE
export LIBERO_PACKAGE
export LIBERO_SPEED
export LIBERO_RANGE
export LIBERO_VOLTAGE
export LIBERO_IOSTD
export PROJ_DUT_SUBMOD_INCDIRS
export PROJ_TB_EXTRA_INCDIRS
export FOCUS_TEST

#=============================================================================
# Phony targets
#=============================================================================
.PHONY: all build project program open check synthesis \
        vivado vivado_synth vivado_impl vivado_download vivado_gui \
        libero libero_steps libero_project libero_synth libero_place_route libero_timing \
        libero_programming libero_export libero_build libero_gui libero_download fpexpress_download \
        lb_all lb_prj lb_syn lb_pr lb_timing lb_pg lb_export lb_gui lb_dl \
        sim sim_quick sim_fault sim_cov \
        help info init clean cleanall \
        prepare_commit_outbin commit tag push

all: build

###############################################################################
# CANONICAL WORKFLOW TARGETS (TOOL-dispatched)
###############################################################################

build:   $(BUILD_TARGET_ALIAS)
project: $(PROJECT_TARGET_ALIAS)
program: $(PROGRAM_TARGET_ALIAS)
open:    $(OPEN_TARGET_ALIAS)
synthesis: libero_synth

###############################################################################
# HELP
###############################################################################
help:
	@echo ""
	@echo "============================================================"
	@echo " FPGA Build System  --  $(PRJ_NAME)"
	@echo " Shared infra: $(INFRA_DIR)"
	@echo "============================================================"
	@echo ""
	@echo " Canonical workflow (default TOOL=libero):"
	@echo "   make info                       - Show resolved configuration"
	@echo "   make check [TOOL=libero|vivado] - Validate tool paths"
	@echo "   make build [TOOL=libero|vivado] - Full build"
	@echo "   make project [TOOL=...]         - Create/refresh project only"
	@echo "   make program [TOOL=...]         - Program device"
	@echo "   make open    [TOOL=...]         - Open tool GUI"
	@echo ""
	@echo " Simulation:"
	@echo "   make sim [SIM_LEVEL=quick|fault|full] [SIM_MODE=-c]"
	@echo "   make sim_quick / sim_fault / sim_cov"
	@echo ""
	@echo " Libero direct:"
	@echo "   make libero / libero_steps / libero_project / libero_build"
	@echo "   make libero_synth / libero_place_route / libero_timing"
	@echo "   make libero_programming / libero_export"
	@echo "   Short aliases: lb_all lb_prj lb_syn lb_pr lb_timing lb_pg lb_export"
	@echo "   make libero_gui / libero_download"
	@echo "   make fpexpress_download JOB=<exported.job> [PROGRAMMER=<id>]"
	@echo ""
	@echo " Vivado direct (reserved):"
	@echo "   make vivado / vivado_synth / vivado_impl"
	@echo "   make vivado_gui / vivado_download"
	@echo ""
	@echo " Utilities:"
	@echo "   make init / clean / cleanall"
	@echo "   make commit [MSG='...'] / tag / push"
	@echo ""

###############################################################################
# INFO
###############################################################################
info:
	@echo "============================================================"
	@echo " $(PRJ_NAME)"
	@echo "============================================================"
	@echo " TOOL:            $(TOOL)  ->  build=$(BUILD_TARGET_ALIAS)"
	@echo " ROOT_DIR:        $(ROOT_DIR)"
	@echo " INFRA_DIR:       $(INFRA_DIR)"
	@echo " TOP_MODULE:      $(TOP_MODULE)"
	@echo " TOP_TB:          $(TOP_TB)"
	@echo " CAN_CORE:        $(CAN_CORE)"
	@echo " VERSION:         $(VERSION)  (tag: $(VERSION_TAG))"
	@echo " PROJ_SIM_CFG: $(ROOT_DIR)/sim/proj.tcl"
	@echo " HDL sources:     $(words $(HDL_SRC)) files in hdl/"
	@echo " IP_DIR:          $(IP_DIR)"
	@echo " COMPONENT_DIR:   $(LIBERO_COMPONENT_DIR)"
	@echo " CONSTR_DIR:      $(CONSTR_DIR)"
	@echo " ------------------------------------------------------------"
	@echo " LIBERO_BASE:     $(LIBERO_BASE)"
	@echo " LIBERO_READY:    $(call file_exists,$(LIBERO))"
	@echo " FPEXPRESS_READY: $(call file_exists,$(FPEXPRESS))"
	@echo " QUESTA_BASE:     $(QUESTA_BASE)"
	@echo " QUESTA_READY:    $(call file_exists,$(VSIM))"
	@echo " VIVADO_BASE:     $(VIVADO_BASE)"
	@echo " VIVADO_READY:    $(call file_exists,$(VIVADO))"
	@echo " DOFILE:          $(DOFILE)"
	@echo "============================================================"

###############################################################################
# CHECK
###############################################################################
check:
ifeq ($(OS),Windows_NT)
	@echo ============================================================
	@echo  Build Environment Check  (TOOL=$(TOOL))
	@echo ============================================================
	@if exist "config.mk" (echo  OK: config.mk found) else (echo ERROR: config.mk not found in project root && exit /b 1)
	@if exist "config.local.mk" (echo  OK: config.local.mk found ^(local overrides active^)) else (echo  INFO: config.local.mk not present ^(optional^))
	@if "$(TOP_MODULE)"=="" (echo ERROR: TOP_MODULE is empty && exit /b 1) else (echo  OK: TOP_MODULE=$(TOP_MODULE))
	@if exist "$(LIBERO).exe" (echo  OK: Libero found at $(LIBERO).exe) else (echo WARN: Libero not found at $(LIBERO).exe)
	@if exist "$(FPEXPRESS).exe" (echo  OK: FPExpress found at $(FPEXPRESS).exe) else (echo WARN: FPExpress not found at $(FPEXPRESS).exe)
	@if exist "$(VSIM).exe" (echo  OK: QuestaSim found at $(VSIM).exe) else (echo WARN: QuestaSim not found at $(VSIM).exe)
	@echo ============================================================
else
	@status=0; \
	echo "============================================================"; \
	echo " Build Environment Check  (TOOL=$(TOOL))"; \
	echo "============================================================"; \
	if [ ! -f "config.mk" ]; then \
		echo "ERROR: config.mk not found in project root"; status=1; \
	else \
		echo " OK: config.mk found"; \
	fi; \
	if [ -f "config.local.mk" ]; then \
		echo " OK: config.local.mk found (local overrides active)"; \
	else \
		echo " INFO: config.local.mk not present (optional)"; \
	fi; \
	if [ -z "$(TOP_MODULE)" ]; then \
		echo "ERROR: TOP_MODULE is empty"; status=1; \
	else \
		echo " OK: TOP_MODULE=$(TOP_MODULE)"; \
	fi; \
	if [ -f "$(LIBERO)" ]; then \
		echo " OK: Libero found at $(LIBERO)"; \
	else \
		echo "WARN: Libero not found at $(LIBERO)"; \
	fi; \
	if [ -f "$(FPEXPRESS)" ]; then \
		echo " OK: FPExpress found at $(FPEXPRESS)"; \
	else \
		echo "WARN: FPExpress not found at $(FPEXPRESS)"; \
	fi; \
	if [ -f "$(VSIM)" ]; then \
		echo " OK: QuestaSim found at $(VSIM)"; \
	else \
		echo "WARN: QuestaSim not found at $(VSIM)"; \
	fi; \
	echo "============================================================"; \
	exit $$status
endif

###############################################################################
# INIT
###############################################################################
init:
	mkdir -p $(HDL_DIR) $(HDL_OUT) $(IP_DIR)
	mkdir -p $(CONSTR_DIR) $(SIM_DIR)/src
	mkdir -p $(PRJ_LIBERO_DIR)
	@echo "Directories initialized."

###############################################################################
# LIBERO  (PHONY — Libero internally manages incremental build state)
# Note: stamp-file approach not used because GNU Make 3.81 on MinGW treats
# Windows absolute paths (E:/...) in prerequisites as "multiple targets".
###############################################################################

libero: libero_project libero_build

libero_steps: libero_project libero_synth libero_place_route libero_timing libero_programming libero_export

lb_all: libero_steps
lb_prj: libero_project
lb_syn: libero_synth
lb_pr: libero_place_route
lb_timing: libero_timing
lb_pg: libero_programming
lb_export: libero_export
lb_gui: libero_gui
lb_dl: libero_download

libero_synth:
	@echo "==== Libero Synthesis ===="
ifeq ($(OS),Windows_NT)
	@if exist libero_synth.log del /f /q libero_synth.log
	$(LIBERO) SCRIPT:$(SCRIPTS_DIR)/libero_synth.tcl "SCRIPT_ARGS:$(TOP_MODULE)" LOGFILE:libero_synth.log
else
	rm -f libero_synth.log
	$(LIBERO) SCRIPT:$(SCRIPTS_DIR)/libero_synth.tcl \
		"SCRIPT_ARGS:$(TOP_MODULE)" LOGFILE:libero_synth.log
endif
	@echo "==== Libero synthesis done ===="
	@powershell -NoProfile -Command "if (Test-Path 'libero_synth.log') { Write-Host '---- libero_synth.log summary ----'; Select-String -Path 'libero_synth.log' -Pattern '####ERROR|Error:|Warning:|SYNTHESIS DONE|COMPLETED SUCCESSFULLY|Check logfile|Timing constraints have been met' | Select-Object -Last 30 }"

libero_place_route:
	@echo "==== Libero Place and Route ===="
ifeq ($(OS),Windows_NT)
	@if exist libero_place_route.log del /f /q libero_place_route.log
	$(LIBERO) SCRIPT:$(SCRIPTS_DIR)/libero_place_route.tcl "SCRIPT_ARGS:$(TOP_MODULE)" LOGFILE:libero_place_route.log
else
	rm -f libero_place_route.log
	$(LIBERO) SCRIPT:$(SCRIPTS_DIR)/libero_place_route.tcl \
		"SCRIPT_ARGS:$(TOP_MODULE)" LOGFILE:libero_place_route.log
endif
	@echo "==== Libero place and route done ===="
	@powershell -NoProfile -Command "if (Test-Path 'libero_place_route.log') { Write-Host '---- libero_place_route.log summary ----'; Select-String -Path 'libero_place_route.log' -Pattern '####ERROR|Error:|Warning:|Reading User PDC|I/O Bank and Globals Assigner|I/O Placement|Placer completed successfully|Router completed successfully|PLACE AND ROUTE DONE|COMPLETED SUCCESSFULLY|Check logfile' | Select-Object -Last 40 }"

libero_timing:
	@echo "==== Libero Timing Verification ===="
ifeq ($(OS),Windows_NT)
	@if exist libero_timing.log del /f /q libero_timing.log
	$(LIBERO) SCRIPT:$(SCRIPTS_DIR)/libero_timing.tcl "SCRIPT_ARGS:$(TOP_MODULE)" LOGFILE:libero_timing.log
else
	rm -f libero_timing.log
	$(LIBERO) SCRIPT:$(SCRIPTS_DIR)/libero_timing.tcl \
		"SCRIPT_ARGS:$(TOP_MODULE)" LOGFILE:libero_timing.log
endif
	@echo "==== Libero timing verification done ===="
	@powershell -NoProfile -Command "if (Test-Path 'libero_timing.log') { Write-Host '---- libero_timing.log summary ----'; Select-String -Path 'libero_timing.log' -Pattern '####ERROR|Error:|Warning:|Timing constraints have been met|TIMING VERIFICATION DONE|COMPLETED SUCCESSFULLY|Check logfile|violat' | Select-Object -Last 40 }"

libero_programming:
	@echo "==== Libero Programming Generation ===="
ifeq ($(OS),Windows_NT)
	@if exist libero_programming.log del /f /q libero_programming.log
	$(LIBERO) SCRIPT:$(SCRIPTS_DIR)/libero_programming.tcl "SCRIPT_ARGS:$(TOP_MODULE)" LOGFILE:libero_programming.log
else
	rm -f libero_programming.log
	$(LIBERO) SCRIPT:$(SCRIPTS_DIR)/libero_programming.tcl \
		"SCRIPT_ARGS:$(TOP_MODULE)" LOGFILE:libero_programming.log
endif
	@echo "==== Libero programming generation done ===="
	@powershell -NoProfile -Command "if (Test-Path 'libero_programming.log') { Write-Host '---- libero_programming.log summary ----'; Select-String -Path 'libero_programming.log' -Pattern '####ERROR|Error:|Warning:|FPGA array data completed successfully|Generate design initialization data|Successfully exported|PROGRAMMING GENERATION COMPLETED|COMPLETED SUCCESSFULLY|digest' | Select-Object -Last 40 }"

libero_export:
	@echo "==== Libero Export ===="
ifeq ($(OS),Windows_NT)
	@if exist libero_export.log del /f /q libero_export.log
	$(LIBERO) SCRIPT:$(SCRIPTS_DIR)/libero_export.tcl "SCRIPT_ARGS:$(TOP_MODULE)" LOGFILE:libero_export.log
else
	rm -f libero_export.log
	$(LIBERO) SCRIPT:$(SCRIPTS_DIR)/libero_export.tcl \
		"SCRIPT_ARGS:$(TOP_MODULE)" LOGFILE:libero_export.log
endif
	@echo "==== Libero export done ===="
	@powershell -NoProfile -Command "if (Test-Path 'libero_export.log') { Write-Host '---- libero_export.log summary ----'; Select-String -Path 'libero_export.log' -Pattern '####ERROR|Error:|Warning:|Successfully exported|LIBERO EXPORT COMPLETED|Output:|digest' | Select-Object -Last 50 }"

libero_project:
	@echo "==== Libero Project Setup ===="
ifeq ($(OS),Windows_NT)
	@if not exist "$(BUILD_DIR)\libero" mkdir "$(BUILD_DIR)\libero"
	@if exist libero_project.log del /f /q libero_project.log
	$(LIBERO) SCRIPT:$(SCRIPTS_DIR)/libero_project.tcl "SCRIPT_ARGS:$(TOP_MODULE)" LOGFILE:libero_project.log
else
	mkdir -p $(BUILD_DIR)/libero
	rm -f libero_project.log
	$(LIBERO) SCRIPT:$(SCRIPTS_DIR)/libero_project.tcl \
		"SCRIPT_ARGS:$(TOP_MODULE)" LOGFILE:libero_project.log
endif
	@echo "==== Libero project done ===="
	@powershell -NoProfile -Command "if (Test-Path 'libero_project.log') { Write-Host '---- libero_project.log summary ----'; Select-String -Path 'libero_project.log' -Pattern '####ERROR|Error:|Warning:|Created new Libero project|Imported|Generating IP|already exists|LIBERO PROJECT CREATED|COMPLETED SUCCESSFULLY' | Select-Object -Last 40 }"

libero_build:
	@echo "==== Libero Build ===="
ifeq ($(OS),Windows_NT)
	@if exist libero_build.log del /f /q libero_build.log
	$(LIBERO) SCRIPT:$(SCRIPTS_DIR)/libero_build.tcl "SCRIPT_ARGS:$(TOP_MODULE)" LOGFILE:libero_build.log
else
	rm -f libero_build.log
	$(LIBERO) SCRIPT:$(SCRIPTS_DIR)/libero_build.tcl \
		"SCRIPT_ARGS:$(TOP_MODULE)" LOGFILE:libero_build.log
endif
	@echo "==== Libero build done ===="
	@powershell -NoProfile -Command "if (Test-Path 'libero_build.log') { Write-Host '---- libero_build.log summary ----'; Select-String -Path 'libero_build.log' -Pattern '####ERROR|Error:|Warning:|Reading User PDC|I/O Placement|Timing constraints have been met|Successfully exported|LIBERO BUILD COMPLETED|Output:|Check logfile' | Select-Object -Last 60 }"

libero_gui:
	$(LIBERO) $(LIBERO_PRJ_FILE)

libero_download:
ifeq ($(OS),Windows_NT)
	@if exist libero_download.log del /f /q libero_download.log
	$(LIBERO) SCRIPT:$(SCRIPTS_DIR)/libero_download.tcl "SCRIPT_ARGS:$(LIBERO_PRJ_FILE)" LOGFILE:libero_download.log
	@powershell -NoProfile -Command "if (Test-Path 'libero_download.log') { Select-String -Path 'libero_download.log' -Pattern 'PROGRAMMING SUCCESSFUL|PROGRAMMING FAILED|####ERROR' }"
else
	rm -f libero_download.log
	$(LIBERO) SCRIPT:$(SCRIPTS_DIR)/libero_download.tcl \
		"SCRIPT_ARGS:$(LIBERO_PRJ_FILE)" LOGFILE:libero_download.log
	grep -E "PROGRAMMING SUCCESSFUL|PROGRAMMING FAILED|####ERROR" \
		libero_download.log 2>/dev/null || true
endif

fpexpress_download:
ifeq ($(OS),Windows_NT)
	@if "$(JOB)"=="" (echo ERROR: JOB path is required && exit /b 1)
	@if exist fpexpress_download.log del /f /q fpexpress_download.log
	$(FPEXPRESS) SCRIPT:$(SCRIPTS_DIR)/fpexpress_download.tcl "SCRIPT_ARGS:$(JOB) $(PROGRAMMER)" LOGFILE:fpexpress_download.log
	@powershell -NoProfile -Command "if (Test-Path 'fpexpress_download.log') { Select-String -Path 'fpexpress_download.log' -Pattern 'FLASHPRO EXPRESS DOWNLOAD COMPLETED|FLASHPRO EXPRESS DOWNLOAD FAILED|####ERROR|####WARNING|Connected programmers|Job status exported' | Select-Object -Last 80 }"
else
	@if [ -z "$(JOB)" ]; then echo "ERROR: JOB path is required"; exit 1; fi
	rm -f fpexpress_download.log
	$(FPEXPRESS) SCRIPT:$(SCRIPTS_DIR)/fpexpress_download.tcl \
		"SCRIPT_ARGS:$(JOB) $(PROGRAMMER)" LOGFILE:fpexpress_download.log
	grep -E "FLASHPRO EXPRESS DOWNLOAD COMPLETED|FLASHPRO EXPRESS DOWNLOAD FAILED|####ERROR|####WARNING|Connected programmers|Job status exported" \
		fpexpress_download.log 2>/dev/null || true
endif

###############################################################################
# VIVADO (reserved for Xilinx targets; TCL scripts TBD)
###############################################################################

vivado: vivado_synth vivado_impl

vivado_synth:
	@echo "==== Vivado Synthesis ===="
	mkdir -p $(BUILD_DIR)/vivado $(LOG_DIR)
	$(VIVADO) -notrace -nojournal -mode batch \
		-source $(SCRIPTS_DIR)/vivado_synth.tcl -tclargs $(TOP_MODULE)

vivado_impl:
	@echo "==== Vivado Implementation ===="
	$(VIVADO) -notrace -nojournal -mode batch \
		-source $(SCRIPTS_DIR)/vivado_impl.tcl -tclargs $(TOP_MODULE)

vivado_download:
	$(VIVADO) -nolog -nojournal -mode batch \
		-source $(SCRIPTS_DIR)/vivado_download.tcl

vivado_gui:
	$(VIVADO) $(VIVADO_PRJ_DIR)/$(PRJ_NAME).xpr

###############################################################################
# SIMULATION
###############################################################################

sim:
	@echo "==== QuestaSim (SIM_LEVEL=$(SIM_LEVEL) CAN_CORE=$(CAN_CORE)) ===="
	cd $(SIM_DIR) && SIM_LEVEL=$(SIM_LEVEL) CAN_CORE=$(CAN_CORE) $(VSIM) $(SIM_MODE) -do $(DOFILE)

sim_quick: SIM_LEVEL=quick
sim_quick: SIM_MODE=-c
sim_quick: sim

sim_fault: SIM_LEVEL=fault
sim_fault: SIM_MODE=-c
sim_fault: sim

sim_cov: SIM_LEVEL=full
sim_cov: SIM_MODE=-c
sim_cov: sim

###############################################################################
# CLEAN
###############################################################################

clean:
ifeq ($(OS),Windows_NT)
	@if exist "$(BUILD_DIR)" rmdir /s /q "$(BUILD_DIR)"
	@if exist "$(SIM_DIR)\sim_out" rmdir /s /q "$(SIM_DIR)\sim_out"
	@if exist "$(SIM_DIR)\vsim.wlf" del /f /q "$(SIM_DIR)\vsim.wlf"
	@if exist "*.jou" del /f /q *.jou
	@if exist "*.log" del /f /q *.log
	@if exist "clockInfo.txt" del /f /q clockInfo.txt
	@echo Clean complete.
else
	rm -rf $(BUILD_DIR)
	rm -f *.jou *.log clockInfo.txt
	rm -rf $(SIM_DIR)/sim_out $(SIM_DIR)/vsim.wlf
	@echo "Clean complete."
endif

cleanall: clean
ifeq ($(OS),Windows_NT)
	@if exist "$(PRJ_LIBERO_DIR)" rmdir /s /q "$(PRJ_LIBERO_DIR)"
	@echo Deep clean complete. outbin preserved: $(HDL_OUT)
else
	rm -rf $(PRJ_LIBERO_DIR)
	@echo "Deep clean complete. outbin preserved: $(HDL_OUT)"
endif

###############################################################################
# GIT ARCHIVE
###############################################################################

prepare_commit_outbin:
	@echo "==== Preparing outbin/ for commit ===="
	mkdir -p $(HDL_OUT)/bakup
	@LATEST=$$(ls -td $(HDL_OUT)/20*_libero_verilog/ 2>/dev/null | head -1); \
	if [ -z "$$LATEST" ]; then \
		echo "WARNING: No timestamped build directories found."; \
	else \
		echo "Keeping: $$LATEST"; \
		for dir in $(HDL_OUT)/20*_libero_verilog/; do \
			[ -d "$$dir" ] || continue; \
			if [ "$${dir%/}" != "$${LATEST%/}" ]; then \
				mv "$$dir" "$(HDL_OUT)/bakup/"; \
			fi; \
		done; \
	fi

commit: prepare_commit_outbin
	@echo "==== Git Commit ===="
	git checkout $(GIT_BRANCH) 2>/dev/null || git checkout -b $(GIT_BRANCH)
	rm -f prj_libero.zip
	$(SEVENZ) a -ssw -tzip -mx=5 prj_libero.zip ./prj_libero/* > /dev/null
	git add .
	@if [ -n "$(MSG)" ]; then \
		git commit -m "$(MSG)"; \
	else \
		git commit -t .gitmessage; \
	fi

# Tags use A.BC company convention (e.g. VERSION=0.4.2 -> tag=0.42)
tag:
	git tag -f "$(VERSION_TAG)"
	@echo "Tagged: $(VERSION_TAG)  (from VERSION=$(VERSION))"

push: tag
	git push $(GIT_REMOTE) $(GIT_BRANCH):$(GIT_BRANCH)
	git push $(GIT_REMOTE) "$(VERSION_TAG)"
	@echo "Pushed $(GIT_BRANCH) -> $(GIT_REMOTE)/$(GIT_BRANCH)  [tag: $(VERSION_TAG)]"
