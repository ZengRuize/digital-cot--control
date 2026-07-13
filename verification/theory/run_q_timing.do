# Compile and run the directed one-cell Q timing proof.
onerror {quit -code 3}

set repo_root  [file normalize [pwd]]
set script_dir [file join $repo_root verification theory]
set modelsim_dir [file join $repo_root sim modelsim]
set results_dir [file join $repo_root results theory_validation]
set work_dir [file join [file normalize $::env(TEMP)] dcot_q_timing_modelsim_work]
set csv_path [file join $results_dir q_timing_rtl.csv]
set status_path [file join $results_dir q_timing_rtl_status.txt]

if {[info exists ::env(DCOT_Q_TIMING_CSV)]} {
    set csv_path [file normalize $::env(DCOT_Q_TIMING_CSV)]
}
if {[info exists ::env(DCOT_Q_TIMING_STATUS)]} {
    set status_path [file normalize $::env(DCOT_Q_TIMING_STATUS)]
}

file mkdir $results_dir
file delete -force $csv_path
file delete -force $status_path
file delete -force $work_dir

cd $modelsim_dir
if {![file exists [file join $modelsim_dir modelsim.ini]]} {
    vmap -c
}
vlib $work_dir
vmap qtiming $work_dir

vlog -sv -work qtiming \
    [file join $repo_root rtl dcot_pulse_gen.v] \
    [file join $repo_root rtl dcot_ton_gen.v] \
    [file join $repo_root rtl dcot_pwm_latch.v] \
    [file join $script_dir tb_q_timing.sv]

vsim -quiet qtiming.tb_q_timing \
    +CSV=[file normalize $csv_path] \
    +STATUS=[file normalize $status_path]
onfinish stop
run -all

if {![file exists $status_path]} {
    puts stderr "Q_TIMING_RUN_FAIL: missing status file"
    quit -code 4
}
set status_fd [open $status_path r]
set status_text [string trim [read $status_fd]]
close $status_fd
if {![string match "PASS *" $status_text]} {
    puts stderr "Q_TIMING_RUN_FAIL: $status_text"
    quit -code 4
}

set csv_fd [open $csv_path r]
set line_count 0
while {[gets $csv_fd line] >= 0} {
    incr line_count
}
close $csv_fd
if {$line_count != 141} {
    puts stderr "Q_TIMING_RUN_FAIL: CSV lines=$line_count expected=141"
    quit -code 4
}

puts "Q_TIMING_MODELSIM_PASS $status_text csv=$csv_path lines=$line_count"
quit -code 0
