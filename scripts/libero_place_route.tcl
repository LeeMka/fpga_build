#-------------------------------------------------------------------------------
# libero_place_route.tcl - Libero place and route only
#-------------------------------------------------------------------------------

source [file dirname [info script]]/common.tcl

resolve_paths
set TOP_MODULE [get_top_module]
set PRJ_FILE "${::PRJ_LIBERO_DIR}/prj_libero.prjx"

print_banner "Libero Place and Route"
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

set ok [run_step "PLACE AND ROUTE" {
    run_tool -name {PLACEROUTE}
}]

save_project
close_project

if {!$ok} {
    exit 1
}

puts ""
puts [string repeat "=" 60]
puts " LIBERO PLACE AND ROUTE COMPLETED SUCCESSFULLY"
puts [string repeat "=" 60]
