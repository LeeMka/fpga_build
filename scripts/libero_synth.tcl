#-------------------------------------------------------------------------------
# libero_synth.tcl - Run Libero synthesis only.
#-------------------------------------------------------------------------------

source [file dirname [info script]]/common.tcl

resolve_paths
set TOP_MODULE [get_top_module]
set PRJ_FILE "${::PRJ_LIBERO_DIR}/prj_libero.prjx"
set CAN_CORE [get_env "CAN_CORE" "lx06"]

print_banner "Libero Synthesis"
puts " PRJ_FILE:   $PRJ_FILE"
puts " TOP_MODULE: $TOP_MODULE"
puts " CAN_CORE:   $CAN_CORE"
puts [string repeat "=" 60]

generate_build_info $::HDL_DIR $CAN_CORE libero

set PRJ_HDL_DIR "${::PRJ_LIBERO_DIR}/hdl"
set src "${::HDL_DIR}/build_info.svh"
set dst "${PRJ_HDL_DIR}/build_info.svh"
if {[file exists $src] && [file isdirectory $PRJ_HDL_DIR]} {
    file copy -force $src $dst
    puts "####INFO: Updated build_info.svh in project"
}
copy_hdl_include_files $::HDL_DIR $PRJ_HDL_DIR $CAN_CORE

if {![file exists $PRJ_FILE]} {
    puts "####ERROR: Project not found: $PRJ_FILE"
    puts "####ERROR: Run 'make project' first."
    exit 1
}

open_project -file $PRJ_FILE
project_settings -abort_flow_on_sdc_errors {FALSE}

if {![run_step "SYNTHESIS" {
    run_tool -name {SYNTHESIZE}
}]} {
    save_project
    close_project
    exit 1
}

save_project
close_project

puts ""
puts [string repeat "=" 60]
puts " LIBERO SYNTHESIS COMPLETED SUCCESSFULLY"
puts [string repeat "=" 60]
