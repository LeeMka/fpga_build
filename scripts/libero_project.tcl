#-------------------------------------------------------------------------------
# libero_project.tcl - Create / update Libero project
#
# Creates a new Libero project, imports HDL and constraint files.
# Usage: libero SCRIPT:<infra>/scripts/libero_project.tcl "SCRIPT_ARGS:<top_module>"
#
# Inputs:  HDL sources, constraints, IP cores
# Outputs: prj_libero/prj_libero.prjx
#-------------------------------------------------------------------------------

source [file dirname [info script]]/common.tcl

#--------------------------------------------------
# Configuration
#--------------------------------------------------
resolve_paths
set TOP_MODULE [get_top_module]

# Device parameters (override via Makefile exports)
set prj_family  [get_env "LIBERO_FAMILY"  "PolarFire"]
set prj_die     [get_env "LIBERO_DIE"     "MPF300T"]
set prj_package [get_env "LIBERO_PACKAGE" "FCG484"]
set prj_speed   [get_env "LIBERO_SPEED"   "STD"]
set prj_range   [get_env "LIBERO_RANGE"   "IND"]
set prj_voltage [get_env "LIBERO_VOLTAGE" "1.0"]
set prj_iostd   [get_env "LIBERO_IOSTD"   "LVCMOS 3.3V"]

# CAN IP variant selection
# CAN_CORE = "lx06" (default) -> use sja1000_ip_lx06 (Verilog, LX06 enhanced)
# CAN_CORE = "vhdl"           -> use sja1000_ip_vhd  (VHDL, requires MIXED HDL mode)
# CAN_CORE = "orig"           -> use sja1000_ip       (Verilog, original Wishbone)
set CAN_CORE [get_env "CAN_CORE" "lx06"]

print_banner "Libero Project Setup"
puts " TOP_MODULE: $TOP_MODULE"
puts " Device:     $prj_family $prj_die $prj_package"
puts " Speed:      $prj_speed  Range: $prj_range"
puts " CAN_CORE:   $CAN_CORE"
puts [string repeat "=" 60]

#--------------------------------------------------
# Remove existing project and create new one
#--------------------------------------------------
if {[file exists $::PRJ_LIBERO_DIR]} {
    file delete -force $::PRJ_LIBERO_DIR
    puts "####INFO: Removed existing project directory"
}

# HDL language for project: VHDL when using VHDL CAN core (ensures .vhd files
# are included in Synplify project), VERILOG otherwise.
if {$CAN_CORE eq "vhdl"} {
    set hdl_lang "VHDL"
} else {
    set hdl_lang "VERILOG"
}

set libero_cmd "new_project \
    -location {$::PRJ_LIBERO_DIR} -name {prj_libero} \
    -family {$prj_family} -die {$prj_die} -package {$prj_package} \
    -die_voltage {$prj_voltage} -adv_options {IO_DEFT_STD:$prj_iostd} \
    -adv_options {TEMPR:$prj_range} \
    -adv_options {RESTRICTPROBEPINS:0} \
    -speed {$prj_speed} -part_range {$prj_range} -hdl {$hdl_lang}"
eval $libero_cmd
puts "####INFO: Created new Libero project"

#--------------------------------------------------
# Import HDL source files
#--------------------------------------------------
set hdl_files [gather_hdl_files $::HDL_DIR $CAN_CORE]
set sv_list  [dict get $hdl_files sv]
set vhd_list [dict get $hdl_files vhd]

puts "####INFO: CAN_CORE=$CAN_CORE: [llength $sv_list] SV/V files, [llength $vhd_list] VHDL files selected"

foreach f $sv_list {
    import_files -hdl_source $f
}
foreach f $vhd_list {
    import_files -hdl_source $f
}

set syn_comps "${::LIBERO_COMPONENT_DIR}/polarfire_syn_comps.v"
if {[file exists $syn_comps]} {
    import_files -hdl_source $syn_comps
    puts "####INFO: Imported PolarFire synthesis components: $syn_comps"
}

# Import auto-generated header (excluded by gather_hdl_files)
set svh_path "${::HDL_DIR}/build_info.svh"
if {[file exists $svh_path]} {
    import_files -hdl_source $svh_path
}
puts "####INFO: Imported [expr {[llength $sv_list] + [llength $vhd_list]}] HDL files + generated headers"

copy_hdl_include_files $::HDL_DIR "${::PRJ_LIBERO_DIR}/hdl" $CAN_CORE

#--------------------------------------------------
# Import constraint files
#--------------------------------------------------
set constr_files [gather_constraint_files $::CONSTR_DIR]
foreach f [dict get $constr_files sdc] {
    import_files -sdc $f
}
foreach f [dict get $constr_files pdc] {
    import_files -io_pdc $f
}

#--------------------------------------------------
# Import and generate IP cores
#--------------------------------------------------
set ip_files [gather_ip_files $::IP_DIR]
foreach f [dict get $ip_files cxf] {
    import_files -cxf $f
    set component_name [file rootname [file tail $f]]
    puts "####INFO: Generating IP: $component_name"
    catch {generate_component -component_name $component_name}
}

#--------------------------------------------------
# Build hierarchy and set root
#--------------------------------------------------
build_design_hierarchy
if {[catch {set_root -module "${TOP_MODULE}::work"} err]} {
    puts "####WARNING: set_root -module ${TOP_MODULE}::work failed: $err"
    set_root $TOP_MODULE
}

#--------------------------------------------------
# Organize constraints for tools
#--------------------------------------------------
set prj_constr_dir "$::PRJ_LIBERO_DIR/constraint"

set sdc_files [lsort [glob -nocomplain ${prj_constr_dir}/*.sdc]]
if {[llength $sdc_files] > 0} {
    set sdc_args {}
    foreach f $sdc_files {
        lappend sdc_args -file $f
    }
    catch {organize_tool_files -tool {SYNTHESIZE}   {*}$sdc_args -input_type {constraint}}
    catch {organize_tool_files -tool {VERIFYTIMING} {*}$sdc_args -input_type {constraint}}
}

set pdc_files [lsort [glob -nocomplain ${prj_constr_dir}/io/*.pdc ${prj_constr_dir}/*.pdc]]
set pr_files [concat $sdc_files $pdc_files]
if {[llength $pr_files] > 0} {
    set pr_args {}
    foreach f $pr_files {
        lappend pr_args -file $f
    }
    catch {organize_tool_files -tool {PLACEROUTE} {*}$pr_args -input_type {constraint}}
}

#--------------------------------------------------
# Save and close
#--------------------------------------------------
save_project
close_project

puts ""
puts [string repeat "=" 60]
puts " LIBERO PROJECT CREATED SUCCESSFULLY"
puts " Project: $::PRJ_LIBERO_DIR/prj_libero.prjx"
puts [string repeat "=" 60]
