# =============================================================================
# sim.do - Unified QuestaSim simulation script for SMU FPGA projects
#
# Shared build infrastructure: E:/fpga_build/sim/sim.do
# Project-specific parameters are passed via environment variables from Makefile.
#
# Usage:
#   make sim               (GUI mode)
#   make sim SIM_MODE=-c   (batch mode)
#   make sim_quick         (batch, quick, no coverage)
#
# Project hooks (set in project config.mk, exported to env):
#   PROJ_DUT_SUBMOD_INCDIRS: extra +incdir+ under hdl/ for sub-modules & DUT-top
#   PROJ_TB_EXTRA_INCDIRS  : extra +incdir+ under hdl/ for testbench top
# Auto-detected from project directory structure (no manual config needed):
#   PF_CCC_C0 presence     : ip/PF_CCC_C0/ directory exists
#   Synthesis comps        : component/polarfire_syn_comps.v file exists
#   HDL sub-directories    : auto-scanned (mirrors gather_hdl_files in common.tcl)
# =============================================================================

# Clean up previous simulation
quit -sim

# Get current time for logging
quietly set LOG_TIME [clock format [clock seconds] -format "%Y%m%d_%H%M%S"]

#--------------------------------------------------
# Load common utilities from shared infra (INFRA_DIR must be set by Makefile)
#--------------------------------------------------
if {[info exists ::env(INFRA_DIR)]} {
    source "$::env(INFRA_DIR)/scripts/common.tcl"
} else {
    error "INFRA_DIR environment variable is not set. Cannot locate common.tcl."
}

if {![info exists ::ROOT_DIR] || $::ROOT_DIR eq ""} {
    if {[info exists ::env(ROOT_DIR)]} {
        set ::ROOT_DIR $::env(ROOT_DIR)
    } else {
        error "ROOT_DIR environment variable is not set."
    }
}
resolve_paths

if {![info exists TOP_TB]} {
    set TOP_TB [get_env "TOP_TB" "tb"]
}

###########################################################
# CAN Core Selection
###########################################################
if {![info exists CAN_CORE]} {
    set CAN_CORE [get_env "CAN_CORE" "lx06"]
}

# Tool-specific paths from environment
quietly set LIBERO_BASE [get_env "LIBERO_BASE" "D:/Microchip/Libero_SoC_v2024.1"]
quietly set QUESTA_BASE [get_env "QUESTA_BASE" "D:/questasim64_2021.1"]

# Sim-specific paths
quietly set TB_DIR      ${::SIM_DIR}/src
quietly set SIM_OUT_DIR ${::SIM_DIR}/sim_out
quietly set WORK_LIB_DIR ${::SIM_DIR}/sim_out/work

###########################################################
# Project hooks (read from environment)
###########################################################
quietly set PROJ_DUT_SUBMOD_INCDIRS [get_env "PROJ_DUT_SUBMOD_INCDIRS" ""]
quietly set PROJ_TB_EXTRA_INCDIRS  [get_env "PROJ_TB_EXTRA_INCDIRS"  ""]
quietly set FOCUS_TEST             [get_env "FOCUS_TEST"             ""]
# PROJ_HAS_PF_CCC, PROJ_HAS_SYN_COMPS, and DUT sub-directories are auto-detected below

# Generate build info header
generate_build_info $::HDL_DIR $CAN_CORE questasim

# Wave file
quietly set WLF_FILE $SIM_OUT_DIR/wave.wlf

file mkdir $SIM_OUT_DIR

###########################################################
# Simulation level (read early - needed for library mgmt)
###########################################################
if {![info exists SIM_LEVEL]} {
    set SIM_LEVEL [get_env "SIM_LEVEL" "full"]
}

#################################################
# Create simulation libraries
#################################################

if {[file exists ${WORK_LIB_DIR}/_info]} {
    quietly set need_recompile 0
    quietly set PREV_LEVEL_FILE   ${SIM_OUT_DIR}/.sim_level
    quietly set PREV_CAN_FILE     ${SIM_OUT_DIR}/.sim_can_core
    if {[file exists $PREV_LEVEL_FILE]} {
        set prev [string trim [read [open $PREV_LEVEL_FILE r]]]
        if {$prev ne $SIM_LEVEL} { set need_recompile 1 }
    } else {
        set need_recompile 1
    }
    if {[file exists $PREV_CAN_FILE]} {
        set prev_can [string trim [read [open $PREV_CAN_FILE r]]]
        if {$prev_can ne $CAN_CORE} { set need_recompile 1 }
    } else {
        set need_recompile 1
    }
    if {$need_recompile} {
        echo "INFO: Configuration changed — forcing full recompile"
        file delete -force ${WORK_LIB_DIR}
        vlib ${WORK_LIB_DIR}
    } else {
        echo "INFO: ${WORK_LIB_DIR} already exists."
    }
} else {
    file delete -force ${WORK_LIB_DIR}
    vlib ${WORK_LIB_DIR}
}
# Record current SIM_LEVEL and CAN_CORE
set fp [open ${SIM_OUT_DIR}/.sim_level w];    puts $fp $SIM_LEVEL; close $fp
set fp [open ${SIM_OUT_DIR}/.sim_can_core w]; puts $fp $CAN_CORE;  close $fp

vmap work ${WORK_LIB_DIR}

# Libero PLI (needed for PolarFire crypto primitives)
quietly set PLI_PATH "${LIBERO_BASE}/Designer/lib/questasim/pli/pf_crypto_win_questa_me64_pli.dll"

# Build vsim library args
quietly set lib_args {}
if {[file exists $PLI_PATH]} {
    lappend lib_args "-pli" $PLI_PATH
}

echo "INFO: CAN core selection = $CAN_CORE"

# Open transcript log file
quietly set LOG_FILE ${SIM_OUT_DIR}/sim_${LOG_TIME}_${CAN_CORE}.log
transcript file $LOG_FILE
echo "INFO: Transcript log: $LOG_FILE"

###########################################################
# Compile design
###########################################################

# Coverage compile flags
quietly set COV_VLOG_ARGS {}
quietly set COV_VCOM_ARGS {}
if {$SIM_LEVEL eq "full"} {
    set COV_VLOG_ARGS "+cover=bcefst"
    set COV_VCOM_ARGS "-cover bcefst"
}

# --- PolarFire behavioral simulation models ---
vlog -work work ${TB_DIR}/pf_sim_models.v

# --- Optional synthesis component wrappers (auto-detected: component/polarfire_syn_comps.v) ---
quietly set COMP_DIR ${::ROOT_DIR}/component
if {[file exists ${COMP_DIR}/polarfire_syn_comps.v]} {
    vlog -work work ${COMP_DIR}/polarfire_syn_comps.v
}

# --- Libero IP cores ---
quietly set IP_DIR ${::IP_DIR}

# PF_INIT_MONITOR_C0 (all projects)
vlog -work work ${IP_DIR}/PF_INIT_MONITOR_C0/PF_INIT_MONITOR_C0_0/PF_INIT_MONITOR_C0_PF_INIT_MONITOR_C0_0_PF_INIT_MONITOR.v
vlog -work work ${IP_DIR}/PF_INIT_MONITOR_C0/PF_INIT_MONITOR_C0.v

# PF_CCC_C0 (auto-detected: present if ip/PF_CCC_C0/ directory exists)
if {[file isdirectory ${IP_DIR}/PF_CCC_C0]} {
    vlog -work work ${IP_DIR}/PF_CCC_C0/PF_CCC_C0_0/PF_CCC_C0_PF_CCC_C0_0_PF_CCC.v
    vlog -work work ${IP_DIR}/PF_CCC_C0/PF_CCC_C0.v
}

# PF_RESET (all projects)
vlog -work work ${IP_DIR}/PF_RESET/PF_RESET_0/core/corereset_pf.v
vlog -work work ${IP_DIR}/PF_RESET/PF_RESET.v

# can_mcu_fifo (all projects)
quietly set FIFO_CORE ${IP_DIR}/can_mcu_fifo/can_mcu_fifo_0/rtl/vlog/core
vlog -work work ${FIFO_CORE}/corefifo_graytobinconv.v
vlog -work work ${FIFO_CORE}/corefifo_nstagessync.v
vlog -work work ${FIFO_CORE}/corefifo_async.v
vlog -work work ${FIFO_CORE}/corefifo_sync.v
vlog -work work ${FIFO_CORE}/corefifo_sync_scntr.v
vlog -work work ${FIFO_CORE}/corefifo_fwft.v
vlog -work work ${FIFO_CORE}/COREFIFO.v
vlog -work work ${FIFO_CORE}/can_mcu_fifo_can_mcu_fifo_0_ram_wrapper.v
vlog -work work ${FIFO_CORE}/can_mcu_fifo_can_mcu_fifo_0_LSRAM_top.v
vlog -sv -work work ${IP_DIR}/can_mcu_fifo/can_mcu_fifo_0/coreparameters.v
vlog -work work ${IP_DIR}/can_mcu_fifo/can_mcu_fifo.v

# uram_rx wrapper + behavioral TPSRAM model (all projects)
vlog -work work ${IP_DIR}/uram_rx/uram_rx.v
vlog -work work ${TB_DIR}/uram_rx_sim_model.v

###########################################################
# SJA1000 CAN core (selected variant only, compiled into work)
###########################################################
if {$CAN_CORE eq "orig"} {
    set sja_files [glob -nocomplain ${::HDL_DIR}/can_ip/sja1000_ip/*.v]
    if {[llength $sja_files] > 0} {
        vlog -work work {*}$COV_VLOG_ARGS +define+CAN_WISHBONE_IF \
            "+incdir+${::HDL_DIR}/can_ip/sja1000_ip" {*}$sja_files
    }
} elseif {$CAN_CORE eq "lx06"} {
    set sja_files [glob -nocomplain ${::HDL_DIR}/can_ip/sja1000_ip_lx06/*.v]
    set sja_sv    [glob -nocomplain ${::HDL_DIR}/can_ip/sja1000_ip_lx06/*.sv]
    set sja_all   [concat $sja_files $sja_sv]
    if {[llength $sja_all] > 0} {
        vlog -work work {*}$COV_VLOG_ARGS +define+CAN_WISHBONE_IF \
            "+incdir+${::HDL_DIR}/can_ip/sja1000_ip_lx06" {*}$sja_all
    }
} elseif {$CAN_CORE eq "vhdl"} {
    set can_pkg_vhd ${::HDL_DIR}/can_ip/sja1000_ip_vhd/can_pkg.vhd
    if {[file exists $can_pkg_vhd]} {
        vcom -2008 -explicit -work work {*}$COV_VCOM_ARGS $can_pkg_vhd
    }
    set sja_vhdl_files [glob -nocomplain ${::HDL_DIR}/can_ip/sja1000_ip_vhd/*.vhd]
    set sja_vhdl_rest {}
    foreach f $sja_vhdl_files {
        if {[file tail $f] ne "can_pkg.vhd"} { lappend sja_vhdl_rest $f }
    }
    if {[llength $sja_vhdl_rest] > 0} {
        vcom -2008 -explicit -work work {*}$COV_VCOM_ARGS {*}$sja_vhdl_rest
    }
} else {
    echo "ERROR: Unknown CAN_CORE=$CAN_CORE. Use lx06, orig, or vhdl."
    return
}

# --- CAN IP: top-level CAN modules (mixed V/SV) ---
set can_v_files [glob -nocomplain ${::HDL_DIR}/can_ip/*.v]
if {[llength $can_v_files] > 0} {
    vlog -sv -work work {*}$COV_VLOG_ARGS \
        "+incdir+${::HDL_DIR}/can_ip" {*}$can_v_files
}
set can_sv_pkg_files [glob -nocomplain ${::HDL_DIR}/can_ip/*_pkg.sv]
if {[llength $can_sv_pkg_files] > 0} {
    vlog -sv -work work {*}$COV_VLOG_ARGS \
        "+incdir+${::HDL_DIR}/can_ip" {*}$can_sv_pkg_files
}
set can_sv_files [glob -nocomplain ${::HDL_DIR}/can_ip/*.sv]
set can_sv_nonpkg {}
foreach f $can_sv_files {
    if {![string match "*_pkg.sv" $f]} { lappend can_sv_nonpkg $f }
}
if {[llength $can_sv_nonpkg] > 0} {
    vlog -sv -work work {*}$COV_VLOG_ARGS \
        "+incdir+${::HDL_DIR}" "+incdir+${::HDL_DIR}/can_ip" {*}$can_sv_nonpkg
}

# --- Design top-level files (V/SV) ---
# Build extra incdir list for DUT top
quietly set dut_extra_incdirs {}
if {$PROJ_DUT_SUBMOD_INCDIRS ne ""} {
    foreach d $PROJ_DUT_SUBMOD_INCDIRS {
        lappend dut_extra_incdirs "+incdir+${::HDL_DIR}/${d}"
    }
}

set dut_v_files [glob -nocomplain ${::HDL_DIR}/*.v]
if {[llength $dut_v_files] > 0} {
    vlog -work work {*}$COV_VLOG_ARGS \
        "+incdir+${::HDL_DIR}" "+incdir+${::HDL_DIR}/can_ip" \
        {*}$dut_extra_incdirs {*}$dut_v_files
}
set dut_sv_files [glob -nocomplain ${::HDL_DIR}/*.sv]
if {[llength $dut_sv_files] > 0} {
    vlog -sv -work work {*}$COV_VLOG_ARGS \
        "+incdir+${::HDL_DIR}" "+incdir+${::HDL_DIR}/can_ip" \
        {*}$dut_extra_incdirs {*}$dut_sv_files
}

# --- Sub-module directories (auto-scanned from hdl/; skips can_ip/ compiled separately above) ---
foreach subdir [glob -nocomplain -type d ${::HDL_DIR}/*] {
    if {[file tail $subdir] eq "can_ip"} continue
    set sub_v [glob -nocomplain ${subdir}/*.v]
    if {[llength $sub_v] > 0} {
        vlog -work work {*}$COV_VLOG_ARGS \
            "+incdir+${::HDL_DIR}" {*}$dut_extra_incdirs {*}$sub_v
    }
    set sub_sv [glob -nocomplain ${subdir}/*.sv]
    if {[llength $sub_sv] > 0} {
        vlog -sv -work work {*}$COV_VLOG_ARGS \
            "+incdir+${::HDL_DIR}" {*}$dut_extra_incdirs {*}$sub_sv
    }
    # Two levels deep (e.g. motor_driver/qv/, motor_driver/sada/)
    foreach subsubdir [glob -nocomplain -type d ${subdir}/*] {
        set ssub_v [glob -nocomplain ${subsubdir}/*.v]
        if {[llength $ssub_v] > 0} {
            vlog -work work {*}$COV_VLOG_ARGS \
                "+incdir+${::HDL_DIR}" {*}$dut_extra_incdirs {*}$ssub_v
        }
        set ssub_sv [glob -nocomplain ${subsubdir}/*.sv]
        if {[llength $ssub_sv] > 0} {
            vlog -sv -work work {*}$COV_VLOG_ARGS \
                "+incdir+${::HDL_DIR}" {*}$dut_extra_incdirs {*}$ssub_sv
        }
    }
}

# --- Testbench files (fixed order: interface -> package -> assertions -> test -> top) ---
quietly set tb_extra_incdirs {}
if {$PROJ_TB_EXTRA_INCDIRS ne ""} {
    foreach d $PROJ_TB_EXTRA_INCDIRS {
        lappend tb_extra_incdirs "+incdir+${::HDL_DIR}/${d}"
    }
}

vlog -sv -work work \
    "+incdir+${::HDL_DIR}" "+incdir+${::HDL_DIR}/can_ip" \
    ${TB_DIR}/can_if.sv
vlog -sv -work work -suppress 7027 \
    "+incdir+${::HDL_DIR}" "+incdir+${::HDL_DIR}/can_ip" "+incdir+${TB_DIR}" \
    ${TB_DIR}/can_pkg.sv
vlog -sv -work work \
    "+incdir+${::HDL_DIR}" "+incdir+${::HDL_DIR}/can_ip" \
    ${TB_DIR}/can_assertions.sv
vlog -sv -work work \
    "+incdir+${::HDL_DIR}" "+incdir+${::HDL_DIR}/can_ip" \
    ${TB_DIR}/can_test.sv
vlog -sv -work work \
    "+incdir+${::HDL_DIR}" "+incdir+${::HDL_DIR}/can_ip" \
    {*}$tb_extra_incdirs \
    ${TB_DIR}/${TOP_TB}.sv

############################################################
# Launch simulation
############################################################
echo "INFO: Simulation level = $SIM_LEVEL"

quietly set vsim_cov_args {}
if {$SIM_LEVEL eq "full"} {
    lappend vsim_cov_args "-coverage"
}

quietly set vsim_focus_args {}
if {$FOCUS_TEST ne ""} {
    lappend vsim_focus_args "+FOCUS_TEST=$FOCUS_TEST"
}

vsim -voptargs=+acc -onfinish stop -sv_seed 1 \
    -wlf $WLF_FILE \
    +SIM_LEVEL=$SIM_LEVEL \
    {*}$vsim_cov_args {*}$vsim_focus_args {*}$lib_args work.${TOP_TB}

# Load waveform if GUI mode and wave.do exists
if {[file exists ${::SIM_DIR}/wave.do]} {
    do ${::SIM_DIR}/wave.do
}

run -all

# Batch mode: save waveform, dump coverage, quit
if {![batch_mode]} {
    echo "INFO: GUI mode — simulation paused."
} else {
    echo "INFO: Waveform: $WLF_FILE"
    if {$SIM_LEVEL eq "full"} {
        quietly set COV_UCDB ${SIM_OUT_DIR}/coverage_${LOG_TIME}_${CAN_CORE}.ucdb
        quietly set COV_RPT  ${SIM_OUT_DIR}/coverage_${LOG_TIME}_${CAN_CORE}.txt
        quietly set COV_HTML ${SIM_OUT_DIR}/coverage_${LOG_TIME}_${CAN_CORE}_html
        coverage save $COV_UCDB
        vcover report $COV_UCDB -output $COV_RPT -details -assert -directive -cvg -code bcefst
        vcover report $COV_UCDB -html -output $COV_HTML -details -assert -directive -cvg -code bcefst
        echo "INFO: Coverage database: $COV_UCDB"
        echo "INFO: Coverage report (text): $COV_RPT"
        echo "INFO: Coverage report (HTML): ${COV_HTML}/index.html"
    } else {
        echo "INFO: Coverage reports skipped (SIM_LEVEL=$SIM_LEVEL)"
    }
    echo "INFO: Simulation log: $LOG_FILE"
    transcript file ""
    quit -f
}
