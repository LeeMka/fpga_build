#-------------------------------------------------------------------------------
# libero_timing.tcl - Libero timing verification only
#-------------------------------------------------------------------------------

source [file dirname [info script]]/common.tcl

resolve_paths
set TOP_MODULE [get_top_module]
set PRJ_FILE "${::PRJ_LIBERO_DIR}/prj_libero.prjx"

print_banner "Libero Timing Verification"
puts " PRJ_FILE:   $PRJ_FILE"
puts " TOP_MODULE: $TOP_MODULE"
puts [string repeat "=" 60]

if {![file exists $PRJ_FILE]} {
    puts "####ERROR: Project not found: $PRJ_FILE"
    puts "####ERROR: Run 'make libero_project' first."
    exit 1
}

open_project -file $PRJ_FILE

catch {
    configure_tool -name {VERIFYTIMING} \
        -params {CONSTRAINTS_COVERAGE:1} \
        -params {FORMAT:TEXT} \
        -params {MAX_EXPANDED_PATHS_TIMING:1} \
        -params {MAX_EXPANDED_PATHS_VIOLATION:0} \
        -params {MAX_PARALLEL_PATHS_TIMING:1} \
        -params {MAX_PARALLEL_PATHS_VIOLATION:1} \
        -params {MAX_PATHS_INTERACTIVE_REPORT:1000} \
        -params {MAX_PATHS_TIMING:5} \
        -params {MAX_PATHS_VIOLATION:20} \
        -params {MAX_TIMING_FAST_HV_LT:1} \
        -params {MAX_TIMING_MULTI_CORNER:1} \
        -params {MAX_TIMING_SLOW_LV_HT:1} \
        -params {MAX_TIMING_SLOW_LV_LT:1} \
        -params {MAX_TIMING_VIOLATIONS_FAST_HV_LT:1} \
        -params {MAX_TIMING_VIOLATIONS_MULTI_CORNER:1} \
        -params {MAX_TIMING_VIOLATIONS_SLOW_LV_HT:1} \
        -params {MAX_TIMING_VIOLATIONS_SLOW_LV_LT:1} \
        -params {MIN_TIMING_FAST_HV_LT:1} \
        -params {MIN_TIMING_MULTI_CORNER:1} \
        -params {MIN_TIMING_SLOW_LV_HT:1} \
        -params {MIN_TIMING_SLOW_LV_LT:1} \
        -params {MIN_TIMING_VIOLATIONS_FAST_HV_LT:1} \
        -params {MIN_TIMING_VIOLATIONS_MULTI_CORNER:1} \
        -params {MIN_TIMING_VIOLATIONS_SLOW_LV_HT:1} \
        -params {MIN_TIMING_VIOLATIONS_SLOW_LV_LT:1} \
        -params {SLACK_THRESHOLD_VIOLATION:0.0} \
        -params {SMART_INTERACTIVE:1}
}

set ok [run_step "TIMING VERIFICATION" {
    run_tool -name {VERIFYTIMING}
}]

save_project
close_project

if {!$ok} {
    exit 1
}

puts ""
puts [string repeat "=" 60]
puts " LIBERO TIMING VERIFICATION COMPLETED SUCCESSFULLY"
puts [string repeat "=" 60]
