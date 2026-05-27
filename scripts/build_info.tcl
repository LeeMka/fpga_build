#-------------------------------------------------------------------------------
# build_info.tcl - Generate build_info.svh
#
# Thin wrapper — can be sourced from any tool (Libero/QuestaSim/standalone).
#
# If common.tcl is already loaded (generate_build_info proc exists), delegates
# to it directly so version-encoding logic stays in one place.
# Otherwise sources common.tcl from the same directory and then calls it.
#
# Version encoding (handled by generate_build_info in common.tcl):
#   VERSION_HEX env set  -> SF_banben = 8'h<HEX>          (MDU)
#   VERSION     env set  -> SF_banben = {2'dA,4'dB,2'dC}  (PCU/HCU/TMC)
#-------------------------------------------------------------------------------

if {[info commands generate_build_info] ne ""} {
    # common.tcl already loaded — call through
    if {[info exists ::HDL_DIR]} {
        set _build_env [expr {[info exists ::env(BUILD_ENV)] ? $::env(BUILD_ENV) : ""}]
        generate_build_info $::HDL_DIR "" $_build_env
    } else {
        puts "####WARNING: build_info.tcl — HDL_DIR not set, skipping"
    }
} else {
    # Standalone mode: source common.tcl from the same directory as this script
    set _this_dir [file dirname [file normalize [info script]]]
    set _common    [file join $_this_dir common.tcl]
    if {[file exists $_common]} {
        source $_common
        # resolve_paths reads env vars set by Makefile
        if {[info commands resolve_paths] ne ""} { resolve_paths }
        set _build_env [expr {[info exists ::env(BUILD_ENV)] ? $::env(BUILD_ENV) : ""}]
        if {[info exists ::HDL_DIR] && $::HDL_DIR ne ""} {
            generate_build_info $::HDL_DIR "" $_build_env
        } elseif {[info exists ::env(HDL_DIR)]} {
            generate_build_info $::env(HDL_DIR) "" $_build_env
        } else {
            puts "####WARNING: build_info.tcl — HDL_DIR not set, skipping"
        }
    } else {
        puts "####ERROR: build_info.tcl — cannot find common.tcl at: $_common"
    }
}
