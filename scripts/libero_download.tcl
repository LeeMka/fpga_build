#-------------------------------------------------------------------------------
# libero_download.tcl - Program device via Libero
#
# Usage: libero SCRIPT:<infra>/scripts/libero_download.tcl "SCRIPT_ARGS:<project.prjx>"
#-------------------------------------------------------------------------------

source [file dirname [info script]]/common.tcl

#--------------------------------------------------
# Get project path
#--------------------------------------------------
if {[llength $argv] == 0} {
    resolve_paths
    set prj_name "${::PRJ_LIBERO_DIR}/prj_libero.prjx"
} else {
    set prj_name [lindex $argv 0]
}

puts "####INFO: Opening project: $prj_name"
if {![file exists $prj_name]} {
    puts "####ERROR: Project file not found: $prj_name"
    exit 1
}
open_project -file $prj_name

#--------------------------------------------------
# Program device
#--------------------------------------------------
puts "####INFO: Starting PROGRAMDEVICE action..."
configure_tool -name {PROGRAMDEVICE} -params {prog_action:PROGRAM}
if {[catch {run_tool -name {PROGRAMDEVICE}} err]} {
    puts "####ERROR: PROGRAMMING FAILED: $err"
    save_project
    close_project
    exit 1
} else {
    puts "####INFO: PROGRAMMING SUCCESSFUL"
}

#--------------------------------------------------
# Save and close
#--------------------------------------------------
save_project
close_project
