#-------------------------------------------------------------------------------
# libero_export.tcl - Export Libero bitstream and programming job only
#-------------------------------------------------------------------------------

source [file dirname [info script]]/common.tcl

resolve_paths
set TOP_MODULE [get_top_module]
set PRJ_FILE "${::PRJ_LIBERO_DIR}/prj_libero.prjx"
set CAN_CORE [get_env "CAN_CORE" "lx06"]

if {$CAN_CORE eq "vhdl"} {
    set outbin_suffix "libero_vhdl"
} else {
    set outbin_suffix "libero_verilog"
}

print_banner "Libero Export"
puts " PRJ_FILE:   $PRJ_FILE"
puts " TOP_MODULE: $TOP_MODULE"
puts " CAN_CORE:   $CAN_CORE"
puts [string repeat "=" 60]

if {![file exists $PRJ_FILE]} {
    puts "####ERROR: Project not found: $PRJ_FILE"
    puts "####ERROR: Run 'make libero_project' first."
    exit 1
}

open_project -file $PRJ_FILE

set OUTPUT_DIR [get_output_path $::HDL_OUT $outbin_suffix]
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

if {$export_ok} {
    foreach log_file [glob -nocomplain ${::PRJ_LIBERO_DIR}/synthesis/*.log] {
        catch {file copy -force $log_file $OUTPUT_DIR}
    }
    foreach log_file [glob -nocomplain ${::PRJ_LIBERO_DIR}/designer/${TOP_MODULE}/*.log] {
        catch {file copy -force $log_file $OUTPUT_DIR}
    }
}

save_project
close_project

if {!$export_ok} {
    catch {file delete -force $OUTPUT_DIR}
    exit 1
}

puts ""
puts [string repeat "=" 60]
puts " LIBERO EXPORT COMPLETED SUCCESSFULLY"
puts " Output: $OUTPUT_DIR"
puts [string repeat "=" 60]
