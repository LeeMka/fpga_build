#-------------------------------------------------------------------------------
# libero_programming.tcl - Generate Libero programming data/file only
#-------------------------------------------------------------------------------

source [file dirname [info script]]/common.tcl

resolve_paths
set TOP_MODULE [get_top_module]
set PRJ_FILE "${::PRJ_LIBERO_DIR}/prj_libero.prjx"

print_banner "Libero Programming Generation"
puts " PRJ_FILE:   $PRJ_FILE"
puts " TOP_MODULE: $TOP_MODULE"
puts [string repeat "=" 60]

if {![file exists $PRJ_FILE]} {
    puts "####ERROR: Project not found: $PRJ_FILE"
    puts "####ERROR: Run 'make libero_project' first."
    exit 1
}

open_project -file $PRJ_FILE

set ok [run_step "GENERATE PROGRAMMING DATA" {
    run_tool -name {GENERATEPROGRAMMINGDATA}
}]

if {$ok} {
    run_step "GENERATE INITIALIZATION DATA" {
        generate_design_initialization_data
    }
}

if {$ok} {
    catch {
        configure_tool -name {GENERATEPROGRAMMINGFILE} \
            -params {program_fabric:true} \
            -params {program_security:false} \
            -params {sanitize_snvm:false}
    }
    set ok [run_step "GENERATE PROGRAMMING FILE" {
        run_tool -name {GENERATEPROGRAMMINGFILE}
    }]
}

save_project
close_project

if {!$ok} {
    exit 1
}

puts ""
puts [string repeat "=" 60]
puts " LIBERO PROGRAMMING GENERATION COMPLETED SUCCESSFULLY"
puts [string repeat "=" 60]
