# Rebuild and run the deterministic RTL equivalence trace.
# Optional environment variables:
#   DCOT_EQ_CYCLES (minimum 10000, default 12000)
#   DCOT_EQ_SEED   (non-zero decimal uint32, default 324508639)

onerror {quit -code 3}

set repo_root  [file normalize [pwd]]
set script_dir [file join $repo_root sim modelsim]
set cycles     12000
set seed       324508639

if {[info exists ::env(DCOT_EQ_CYCLES)]} {
    set cycles $::env(DCOT_EQ_CYCLES)
}
if {[info exists ::env(DCOT_EQ_SEED)]} {
    set seed $::env(DCOT_EQ_SEED)
}
if {$cycles < 10000} {
    puts stderr "DCOT_EQ_CYCLES must be at least 10000"
    quit -code 3
}
if {$seed == 0} {
    puts stderr "DCOT_EQ_SEED must be non-zero"
    quit -code 3
}

set results_dir [file join $repo_root results]
set csv_path    [file join $results_dir rtl_equivalence_trace.csv]
set status_path [file join $results_dir rtl_equivalence_status.txt]
file mkdir $results_dir
file delete -force $csv_path
file delete -force $status_path

do [file join $script_dir compile_equivalence.do]

vsim -quiet work.tb_dcot_equivalence \
    +CYCLES=$cycles \
    +SEED=$seed \
    +CSV=[file normalize $csv_path] \
    +STATUS=[file normalize $status_path]
onfinish stop
run -all

if {![file exists $status_path]} {
    puts stderr "RUN_FAIL: testbench did not create PASS status"
    quit -code 4
}
set status_fd [open $status_path r]
set status_text [string trim [read $status_fd]]
close $status_fd
if {![string match "PASS *" $status_text]} {
    puts stderr "RUN_FAIL: $status_text"
    quit -code 4
}

set csv_fd [open $csv_path r]
set line_count 0
while {[gets $csv_fd line] >= 0} {
    incr line_count
}
close $csv_fd
set expected_lines [expr {$cycles + 1}]
if {$line_count != $expected_lines} {
    puts stderr "RUN_FAIL: CSV lines=$line_count expected=$expected_lines"
    quit -code 4
}

puts "RUN_PASS $status_text csv=$csv_path lines=$line_count"
quit -code 0
