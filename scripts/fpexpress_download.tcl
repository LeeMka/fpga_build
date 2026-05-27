#-------------------------------------------------------------------------------
# fpexpress_download.tcl - Program device via standalone FlashPro Express
#
# Usage:
#   FPExpress SCRIPT:<infra>/scripts/fpexpress_download.tcl \
#       "SCRIPT_ARGS:<design.job> [programmer_id] [work_dir]"
#
# This script programs the design action already stored in the exported Libero
# .job file. Pass programmer_id to target one programmer; omit it to use all
# connected programmers enabled by FlashPro Express.
#-------------------------------------------------------------------------------

proc timestamp {} {
    return [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]
}

proc banner {title} {
    puts [string repeat "=" 60]
    puts " $title"
    puts [string repeat "=" 60]
}

proc fail {msg} {
    puts "####ERROR: $msg"
    exit 1
}

proc run_step {name body} {
    puts ""
    puts "####INFO: [timestamp] - $name ..."
    set rc [catch {uplevel 1 $body} err]
    if {$rc != 0} {
        puts "####ERROR: $name FAILED: $err"
        return 0
    }
    puts "####INFO: [timestamp] - $name DONE"
    return 1
}

if {[llength $argv] < 1} {
    fail {Missing .job file. Usage: SCRIPT_ARGS:<design.job> [programmer_id] [work_dir]}
}

set job_file [file normalize [lindex $argv 0]]
if {![file exists $job_file]} {
    fail "Job file not found: $job_file"
}

set programmer_id ""
if {[llength $argv] >= 2} {
    set programmer_id [lindex $argv 1]
}

if {[llength $argv] >= 3} {
    set work_dir [file normalize [lindex $argv 2]]
} else {
    set work_dir [file normalize [file join [file dirname $job_file] fpexpress]]
}
if {![file exists $work_dir]} {
    file mkdir $work_dir
}

set job_stem [file rootname [file tail $job_file]]
set pro_file [file join $work_dir "${job_stem}.pro"]
set fp_log   [file join $work_dir "${job_stem}_fpexpress.log"]
set status_file [file join $work_dir "${job_stem}_job_status.xml"]

banner "FlashPro Express Download"
puts " Timestamp:     [timestamp]"
puts " JOB_FILE:      $job_file"
puts " WORK_DIR:      $work_dir"
puts " PRO_FILE:      $pro_file"
if {$programmer_id ne ""} {
    puts " PROGRAMMER_ID: $programmer_id"
} else {
    puts " PROGRAMMER_ID: <all enabled programmers>"
}
puts [string repeat "=" 60]

set ok [run_step "CREATE JOB PROJECT" {
    create_job_project \
        -job_project_location $pro_file \
        -job_file $job_file \
        -overwrite 1
}]

if {$ok} {
    set ok [run_step "OPEN JOB PROJECT AND CONNECT PROGRAMMERS" {
        open_project -project $pro_file -connect_programmers 1
    }]
}

if {$ok} {
    set ok [run_step "REFRESH PROGRAMMER LIST" {
        refresh_prg_list
    }]
}

if {$ok} {
    set prg_info_rc [catch {
        puts "####INFO: Connected programmers: [get_programmer_info]"
    } prg_info_err
    if {$prg_info_rc != 0} {
        puts "####WARNING: Could not query programmer info: $prg_info_err"
    }
}

if {$ok} {
    if {$programmer_id ne ""} {
        set ok [run_step "RUN SELECTED ACTIONS ON $programmer_id" {
            run_selected_actions -name $programmer_id
        }]
    } else {
        set ok [run_step "RUN SELECTED ACTIONS ON ALL ENABLED PROGRAMMERS" {
            run_selected_actions
        }]
    }
}

if {$ok} {
    set status_rc [catch {
        set devices_left [get_job_status -job_status_file $status_file]
        puts "####INFO: Job status exported: $status_file"
        puts "####INFO: Devices left in job status: $devices_left"
    } status_err
    if {$status_rc != 0} {
        puts "####WARNING: Could not export job status: $status_err"
    }
}

catch {save_log -file $fp_log}
puts "####INFO: FlashPro Express log: $fp_log"

if {!$ok} {
    puts ""
    puts [string repeat "=" 60]
    puts " FLASHPRO EXPRESS DOWNLOAD FAILED"
    puts [string repeat "=" 60]
    exit 1
}

puts ""
puts [string repeat "=" 60]
puts " FLASHPRO EXPRESS DOWNLOAD COMPLETED SUCCESSFULLY"
puts [string repeat "=" 60]
