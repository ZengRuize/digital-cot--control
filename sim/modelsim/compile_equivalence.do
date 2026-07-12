# Compile the four-phase DCOT equivalence DUT and trace-generating testbench.
# Invoke from the repository root with:
#   vsim -c -do "do sim/modelsim/compile_equivalence.do; quit -code 0"

onerror {quit -code 2}

set repo_root  [file normalize [pwd]]
set script_dir [file join $repo_root sim modelsim]
set work_dir   [file join $script_dir work_equivalence]

cd $script_dir
if {![file exists [file join $script_dir modelsim.ini]]} {
    vmap -c
}

if {[file exists $work_dir]} {
    catch {vdel -lib work -all}
}
vlib $work_dir
vmap work $work_dir

vlog -sv -work work \
    [file join $repo_root rtl dcot_state_5cycle.v] \
    [file join $repo_root rtl dcot_average_current_4phase.v] \
    [file join $repo_root rtl dcot_control_4phase.v] \
    [file join $repo_root rtl dcot_pulse_gen.v] \
    [file join $repo_root rtl dcot_ton_gen.v] \
    [file join $repo_root rtl dcot_pwm_latch.v] \
    [file join $repo_root rtl dcot_4phase_top.v] \
    [file join $repo_root rtl dcot_4phase_cosim_wrapper.v] \
    [file join $repo_root rtl tb_dcot_equivalence.sv]

puts "COMPILE_PASS library=$work_dir"
