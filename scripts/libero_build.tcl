#-------------------------------------------------------------------------------
# libero_build.tcl - Libero Full Build (synth -> P&R -> timing -> bitstream)
#
# Opens an existing project and runs all build stages.
# Usage: libero SCRIPT:<infra>/scripts/libero_build.tcl "SCRIPT_ARGS:<top_module>"
#
# Inputs:  prj_libero/prj_libero.prjx (created by libero_project.tcl)
# Outputs: outbin/<timestamp>/ (programming files)
#-------------------------------------------------------------------------------

source [file dirname [info script]]/common.tcl

#--------------------------------------------------
# Configuration
#--------------------------------------------------
resolve_paths
set TOP_MODULE [get_top_module]
set PRJ_FILE "${::PRJ_LIBERO_DIR}/prj_libero.prjx"
set CAN_CORE [get_env "CAN_CORE" "lx06"]

# Determine outbin suffix from CAN_CORE
if {$CAN_CORE eq "vhdl"} {
    set outbin_suffix "libero_vhdl"
} else {
    set outbin_suffix "libero_verilog"
}

print_banner "Libero Build"
puts " PRJ_FILE:   $PRJ_FILE"
puts " TOP_MODULE: $TOP_MODULE"
puts " CAN_CORE:   $CAN_CORE"
puts [string repeat "=" 60]

#--------------------------------------------------
# Generate build info (with CAN_CORE and Libero environment macro)
#--------------------------------------------------
generate_build_info $::HDL_DIR $CAN_CORE libero

#--------------------------------------------------
# Copy updated generated headers to project hdl directory
#--------------------------------------------------
set PRJ_HDL_DIR "${::PRJ_LIBERO_DIR}/hdl"
foreach svh {build_info.svh} {
    set src "${::HDL_DIR}/${svh}"
    set dst "${PRJ_HDL_DIR}/${svh}"
    if {[file exists $src] && [file isdirectory $PRJ_HDL_DIR]} {
        file copy -force $src $dst
        puts "####INFO: Updated $svh in project"
    }
}
copy_hdl_include_files $::HDL_DIR $PRJ_HDL_DIR $CAN_CORE

#--------------------------------------------------
# Compute output directory path (created only after successful export)
#--------------------------------------------------
set OUTPUT_DIR [get_output_path $::HDL_OUT $outbin_suffix]

#--------------------------------------------------
# Open project
#--------------------------------------------------
if {![file exists $PRJ_FILE]} {
    puts "####ERROR: Project not found: $PRJ_FILE"
    puts "####ERROR: Run 'make libero_project' first."
    exit 1
}
open_project -file $PRJ_FILE

#--------------------------------------------------
# Step 1: Synthesis
#--------------------------------------------------
project_settings -abort_flow_on_sdc_errors {FALSE}

set synth_ok [run_step "SYNTHESIS" {
    run_tool -name {SYNTHESIZE}
}]

if {!$synth_ok} {
    save_project; close_project; exit 1
}

#--------------------------------------------------
# Step 2: Place and Route
#--------------------------------------------------
catch {
    configure_tool -name {PLACEROUTE} \
        -params {DELAY_ANALYSIS:MAX} \
        -params {EFFORT_LEVEL:false} \
        -params {GB_DEMOTION:true} \
        -params {INCRPLACEANDROUTE:false} \
        -params {IOREG_COMBINING:false} \
        -params {MULTI_PASS_LAYOUT:false} \
        -params {PDPR:false} \
        -params {RANDOM_SEED:0} \
        -params {REPAIR_MIN_DELAY:true} \
        -params {REPLICATION:true} \
        -params {STOP_ON_FIRST_PASS:true} \
        -params {TDPR:true}
}

if {![run_step "PLACE AND ROUTE" {
    run_tool -name {PLACEROUTE}
}]} {
    save_project; close_project; exit 1
}

#--------------------------------------------------
# Step 3: Timing verification
#--------------------------------------------------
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

run_step "TIMING VERIFICATION" {
    run_tool -name {VERIFYTIMING}
}

#--------------------------------------------------
# Step 4: Generate programming data
#--------------------------------------------------
if {![run_step "GENERATE PROGRAMMING DATA" {
    run_tool -name {GENERATEPROGRAMMINGDATA}
}]} {
    save_project; close_project; exit 1
}

#--------------------------------------------------
# Step 4b: Generate design initialization data
#--------------------------------------------------
run_step "GENERATE INITIALIZATION DATA" {
    generate_design_initialization_data
}

#--------------------------------------------------
# Step 5: Generate programming file
#--------------------------------------------------
catch {
    configure_tool -name {GENERATEPROGRAMMINGFILE} \
        -params {program_fabric:true} \
        -params {program_security:false} \
        -params {sanitize_snvm:false}
}

run_step "GENERATE PROGRAMMING FILE" {
    run_tool -name {GENERATEPROGRAMMINGFILE}
}

#--------------------------------------------------
# Step 6: Export bitstream and programming job
#--------------------------------------------------
ensure_dir $OUTPUT_DIR

set export_ok [run_step "EXPORT PROGRAMMING FILES" {
    export_bitstream_file \
        -file_name "${TOP_MODULE}" \
        -export_dir "${OUTPUT_DIR}" \
        -format {STP DAT PPD} \
        -limit_SVF_file_size 0 \
        -limit_SVF_file_by_max_filesize_or_vectors {SIZE} \
        -svf_max_filesize {1024} \
        -svf_max_vectors {1000} \
        -trusted_facility_file 1 \
        -trusted_facility_file_components {FABRIC SNVM} \
        -zeroization_likenew_action 0 \
        -zeroization_unrecoverable_action 0

    export_prog_job \
        -job_file_name "${TOP_MODULE}" \
        -export_dir "${OUTPUT_DIR}" \
        -bitstream_file_type {TRUSTED_FACILITY} \
        -bitstream_file_components {FABRIC SNVM} \
        -zeroization_likenew_action 0 \
        -zeroization_unrecoverable_action 0 \
        -program_design 1 \
        -program_spi_flash 0 \
        -design_bitstream_format {PPD}
}]

#--------------------------------------------------
# Copy synthesis and P&R logs to output directory
#--------------------------------------------------
if {$export_ok} {
    foreach log_file [glob -nocomplain ${::PRJ_LIBERO_DIR}/synthesis/*.log] {
        catch {file copy -force $log_file $OUTPUT_DIR}
        puts "####INFO: Copied [file tail $log_file] to output directory"
    }
    foreach log_file [glob -nocomplain ${::PRJ_LIBERO_DIR}/designer/${TOP_MODULE}/*.log] {
        catch {file copy -force $log_file $OUTPUT_DIR}
        puts "####INFO: Copied [file tail $log_file] to output directory"
    }
}

#--------------------------------------------------
# Save and close
#--------------------------------------------------
save_project
close_project

if {!$export_ok} {
    catch {file delete -force $OUTPUT_DIR}
    puts ""
    puts "####ERROR: EXPORT FAILED — no output directory created"
    exit 1
}

puts ""
puts [string repeat "=" 60]
puts " LIBERO BUILD COMPLETED SUCCESSFULLY"
puts " Output: $OUTPUT_DIR"
puts [string repeat "=" 60]
