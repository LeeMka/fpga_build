#-------------------------------------------------------------------------------
# common.tcl - Shared TCL utilities for SMU FPGA projects
#
# Vivado / Libero / QuestaSim — single source of truth
#
# Source this file at the top of every tool-specific TCL script:
#   source [file dirname [info script]]/common.tcl
#
# Or from sim.do (QuestaSim):
#   source "$::env(INFRA_DIR)/scripts/common.tcl"
#
# Provides:
#   - get_env          : read env var with fallback
#   - ensure_dir       : create directory if not exists
#   - resolve_paths    : set all standard path variables from env
#   - gather_hdl_files : collect HDL source files
#   - gather_constraint_files : collect constraint files
#   - gather_ip_files  : collect IP core files
#   - print_banner     : print configuration summary
#   - generate_build_info : generate build_info.svh (supports VERSION and VERSION_HEX)
#   - get_output_path  : compute timestamped output directory path
#   - make_output_dir  : create timestamped output directory, return path
#   - run_step         : execute build step with error handling
#-------------------------------------------------------------------------------

#--------------------------------------------------
# Read environment variable with default
#--------------------------------------------------
proc get_env {name default} {
    if {[info exists ::env($name)]} {
        return $::env($name)
    }
    return $default
}

#--------------------------------------------------
# Create directory if it does not exist
#--------------------------------------------------
proc ensure_dir {dir} {
    if {![file exists $dir]} {
        file mkdir $dir
        puts "####INFO: Created directory: $dir"
    }
}

#--------------------------------------------------
# Resolve all standard paths from environment
#--------------------------------------------------
proc resolve_paths {} {
    if {![info exists ::ROOT_DIR] || $::ROOT_DIR eq ""} {
        set ::ROOT_DIR [get_env "ROOT_DIR" [pwd]]
    }
    foreach {var suffix} {
        HDL_DIR      hdl
        IP_DIR       ip
        LIBERO_COMPONENT_DIR component
        CONSTR_DIR   constraint
        HDL_OUT      outbin
        SIM_DIR      sim
        BUILD_DIR    .build
    } {
        set ::$var [get_env $var "${::ROOT_DIR}/${suffix}"]
    }
    set ::PRJ_LIBERO_DIR [get_env "PRJ_LIBERO_DIR" "${::ROOT_DIR}/prj_libero"]
}

#--------------------------------------------------
# Get TOP_MODULE from argv or environment
#--------------------------------------------------
proc get_top_module {} {
    if {[llength $::argv] > 0} {
        return [lindex $::argv 0]
    }
    return [get_env "TOP_MODULE" "top_module"]
}

#--------------------------------------------------
# Return true for HDL files that should not be imported as design sources.
#--------------------------------------------------
proc should_skip_hdl_file {path} {
    set norm [string map {\\ /} $path]
    set lower [string tolower $norm]
    set tail [file tail $norm]

    if {$tail eq "build_info.svh"} { return 1 }
    if {[string match "*.bak" $tail]} { return 1 }
    if {[string match "*.bak.*" $tail]} { return 1 }
    if {[string match "*_tb.v" $tail] || [string match "*_tb.sv" $tail]} { return 1 }
    if {[string match "tb_*.v" $tail] || [string match "tb_*.sv" $tail]} { return 1 }
    if {$tail eq "top_define.v"} { return 1 }
    if {[string match "*testbench*" $lower]} { return 1 }
    if {[string match "*/test/*" $lower]} { return 1 }

    return 0
}

#--------------------------------------------------
# Recursively collect files under a directory for the provided glob patterns.
#--------------------------------------------------
proc recursive_glob {root patterns} {
    set result {}
    if {![file isdirectory $root]} {
        return $result
    }

    foreach pattern $patterns {
        foreach f [glob -nocomplain -type f -directory $root $pattern] {
            lappend result $f
        }
    }
    foreach d [glob -nocomplain -type d -directory $root *] {
        foreach f [recursive_glob $d $patterns] {
            lappend result $f
        }
    }

    return $result
}

#--------------------------------------------------
# Collect HDL source files (Verilog/SV + VHDL)
# Returns a dict with keys: sv, vhd
#--------------------------------------------------
proc gather_hdl_files {hdl_dir {can_core "lx06"}} {
    set sv_files {}
    set vhd_files {}

    foreach f [recursive_glob $hdl_dir [list *.v *.sv *.svh *.vh]] {
        set norm [string map {\\ /} $f]
        if {[string match "*/sja1000_ip_lx06/*" $norm] && $can_core ne "lx06"} continue
        if {[string match "*/sja1000_ip_vhd/*"  $norm] && $can_core ne "vhdl"} continue
        if {[string match "*/sja1000_ip/*"      $norm] && $can_core ne "orig"} continue
        if {![should_skip_hdl_file $f]} {
            lappend sv_files $f
        }
    }

    foreach f [recursive_glob $hdl_dir [list *.vhd]] {
        set norm [string map {\\ /} $f]
        if {[string match "*/sja1000_ip_vhd/*" $norm] && $can_core ne "vhdl"} continue
        if {![should_skip_hdl_file $f]} {
            lappend vhd_files $f
        }
    }

    return [list sv [lsort -unique $sv_files] vhd [lsort -unique $vhd_files]]
}

#--------------------------------------------------
# Return a path below root, preserving the source tree layout.
#--------------------------------------------------
proc path_relative_under {root path} {
    set root_norm [string trimright [string map {\\ /} [file normalize $root]] /]
    set path_norm [string map {\\ /} [file normalize $path]]
    set root_cmp [string tolower $root_norm]
    set path_cmp [string tolower $path_norm]

    if {$path_cmp eq $root_cmp} {
        return ""
    }

    set prefix "${root_cmp}/"
    if {[string first $prefix $path_cmp] == 0} {
        return [string range $path_norm [string length $prefix] end]
    }

    return ""
}

#--------------------------------------------------
# Copy files referenced by `include into the Libero project HDL directory while
# preserving source subdirectories. Libero copies imported HDL into a flat hdl
# folder, so relative includes such as ./can_ip/global_defines.svh need this
# mirror tree to remain resolvable during hierarchy and synthesis steps.
#--------------------------------------------------
proc copy_hdl_include_files {hdl_dir prj_hdl_dir {can_core "lx06"}} {
    if {![file isdirectory $hdl_dir] || ![file isdirectory $prj_hdl_dir]} {
        return
    }

    set hdl_files [gather_hdl_files $hdl_dir $can_core]
    set source_files [concat [dict get $hdl_files sv] [dict get $hdl_files vhd]]
    set copied {}

    foreach f $source_files {
        if {![file exists $f]} {
            continue
        }

        set in [open $f r]
        while {[gets $in line] >= 0} {
            if {![regexp {^[ \t]*`include[ \t]+"([^"]+)"} $line -> include_path]} {
                continue
            }

            set src [file normalize [file join [file dirname $f] $include_path]]
            if {![file exists $src] || [file isdirectory $src]} {
                puts "####WARNING: Include file not found: $include_path referenced by $f"
                continue
            }

            set rel [path_relative_under $hdl_dir $src]
            if {$rel eq ""} {
                continue
            }
            if {[lsearch -exact $copied $rel] >= 0} {
                continue
            }

            set dst [file join $prj_hdl_dir $rel]
            ensure_dir [file dirname $dst]
            file copy -force $src $dst
            lappend copied $rel
        }
        close $in
    }

    if {[llength $copied] > 0} {
        puts "####INFO: Mirrored [llength $copied] HDL include files into project hdl tree"
    }
}

#--------------------------------------------------
# Collect constraint files
# Returns a dict with keys: xdc, sdc, pdc
#--------------------------------------------------
proc gather_constraint_files {constr_dir} {
    set pdc_files {}
    foreach f [glob -nocomplain ${constr_dir}/*.pdc ${constr_dir}/io/*.pdc] {
        lappend pdc_files $f
    }

    return [list \
        xdc [glob -nocomplain ${constr_dir}/*.xdc] \
        sdc [glob -nocomplain ${constr_dir}/*.sdc] \
        pdc [lsort -unique $pdc_files] \
    ]
}

#--------------------------------------------------
# Collect IP files
# Returns a dict with keys: xci (Vivado), cxf (Libero)
#--------------------------------------------------
proc gather_ip_files {ip_dir} {
    set component_dir [get_env "LIBERO_COMPONENT_DIR" ""]
    set cxf_files {}
    foreach f [glob -nocomplain ${ip_dir}/*/*.cxf] {
        lappend cxf_files $f
    }
    if {$component_dir ne ""} {
        foreach f [glob -nocomplain ${component_dir}/work/*/*.cxf] {
            lappend cxf_files $f
        }
    }

    return [list \
        xci [glob -nocomplain ${ip_dir}/*/*.xci] \
        cxf [lsort -unique $cxf_files] \
    ]
}

#--------------------------------------------------
# Generate build_info.svh with build timestamp and version
#
# Version encoding: VERSION env var (A.B.C format)
#   SF_banben = {2'dA, 4'dB, 2'dC}  (8-bit field)
#   Range: A≃3, B≤15, C≃3
#
# build_env: libero | vivado | questasim
#--------------------------------------------------
proc generate_build_info {hdl_dir {can_core ""} {build_env ""}} {
    set file_name "${hdl_dir}/build_info.svh"
    set systime [clock seconds]
    set DATE [clock format $systime -format %Y%m%d]
    set TIME [clock format $systime -format %H%M%S]

    set f [open $file_name w]
    puts $f "// Auto-generated by common.tcl — do not edit"
    puts $f "`ifndef BUILD_INFO_SVH"
    puts $f "`define BUILD_INFO_SVH"
    puts $f "`define BUILD_DATE \"$DATE\""
    puts $f "`define BUILD_TIME \"$TIME\""

    # Version encoding: A.B.C -> SF_banben = {2'dA, 4'dB, 2'dC}
    set version_str [get_env "VERSION" "0.1.0"]
    set version_a 0
    set version_b 1
    set version_c 0
    if {[regexp {^([0-9]+)\.([0-9]+)\.([0-9]+)$} $version_str -> va vb vc]} {
        set version_a $va
        set version_b $vb
        set version_c $vc
        if {($version_a < 0) || ($version_a > 3) || ($version_b < 0) || ($version_b > 15) \
                || ($version_c < 0) || ($version_c > 3)} {
            puts "####WARNING: VERSION=$version_str out of range, fallback to 0.1.0"
            set version_a 0; set version_b 1; set version_c 0
        }
    } else {
        puts "####WARNING: Invalid VERSION format VERSION=$version_str, expected A.B.C, fallback to 0.1.0"
    }
    puts $f "`define SF_banben {2'd$version_a, 4'd$version_b, 2'd$version_c}"
    puts "####INFO: VERSION=$version_str -> SF_banben={$version_a,$version_b,$version_c}"

    # Use `define macros (not parameter) so include guards prevent redeclaration
    # when build_info.svh is included by multiple .sv files in the same compilation
    puts $f "`define BUILD_DATE_NUM 32'h$DATE"
    puts $f "`define BUILD_TIME_NUM 32'h$TIME"
    switch -- $build_env {
        libero    { puts $f "`define ENV_LIBERO" }
        vivado    { puts $f "`define ENV_VIVADO" }
        questasim { puts $f "`define QUESTASIM" }
    }
    if {$can_core eq "vhdl"} {
        puts $f "`define USE_VHDL_CORE"
    }
    puts $f "`endif"
    close $f
    puts "####INFO: Generated $file_name ($DATE $TIME, CAN_CORE=$can_core, BUILD_ENV=$build_env)"
}

#--------------------------------------------------
# Compute timestamped output directory path (does NOT create it)
#--------------------------------------------------
proc get_output_path {base_dir {suffix ""}} {
    set sysTime [clock seconds]
    set formatTime [clock format $sysTime -format %Y%m%d%H%M%S]
    if {$suffix ne ""} {
        return "${base_dir}/${formatTime}_${suffix}"
    } else {
        return "${base_dir}/${formatTime}"
    }
}

#--------------------------------------------------
# Create timestamped output directory, return path
#--------------------------------------------------
proc make_output_dir {base_dir {suffix ""}} {
    set output_dir [get_output_path $base_dir $suffix]
    ensure_dir $output_dir
    return $output_dir
}

#--------------------------------------------------
# Print configuration banner
#--------------------------------------------------
proc print_banner {tool_name} {
    puts [string repeat "=" 60]
    puts " $tool_name Build Configuration"
    puts [string repeat "=" 60]
    puts " ROOT_DIR:     $::ROOT_DIR"
    puts " HDL_DIR:      $::HDL_DIR"
    puts " IP_DIR:       $::IP_DIR"
    puts " CONSTR_DIR:   $::CONSTR_DIR"
    puts " HDL_OUT:      $::HDL_OUT"
    puts " BUILD_DIR:    $::BUILD_DIR"
    puts " PRJ_DIR:      $::PRJ_LIBERO_DIR"
    puts " Timestamp:    [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"
    puts [string repeat "=" 60]
}

#--------------------------------------------------
# Run a build step with error handling
# Returns 1 on success, 0 on failure
#--------------------------------------------------
proc run_step {step_name body} {
    puts ""
    puts "==== $step_name ===="
    set rc [catch {uplevel 1 $body} err]
    if {$rc != 0} {
        puts "####ERROR: $step_name FAILED: $err"
        return 0
    }
    puts "==== $step_name DONE ===="
    return 1
}
