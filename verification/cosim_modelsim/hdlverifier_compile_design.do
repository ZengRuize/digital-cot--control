# Create design library
vlib work
# Create and open project
project new . compile_project
project open compile_project
# Resolve the repository from this DO file. The generated MATLAB helper feeds
# this file through stdin, where [info script] is empty, after cd'ing here.
set DO_SCRIPT [info script]
if {$DO_SCRIPT eq ""} {
    set DO_DIR [file normalize [pwd]]
} else {
    set DO_DIR [file dirname [file normalize $DO_SCRIPT]]
}
set REPO_ROOT [file normalize [file join $DO_DIR .. ..]]
set SRC1 [file normalize [file join $REPO_ROOT rtl]]
puts "HDLVERIFIER_COMPILED_RTL_ROOT=$SRC1"
# Add source files to project
project addfile "$SRC1/dcot_state_5cycle.v"
project addfile "$SRC1/dcot_average_current_4phase.v"
project addfile "$SRC1/dcot_control_4phase.v"
project addfile "$SRC1/dcot_pulse_gen.v"
project addfile "$SRC1/dcot_ton_gen.v"
project addfile "$SRC1/dcot_pwm_latch.v"
project addfile "$SRC1/dcot_4phase_top.v"
project addfile "$SRC1/dcot_4phase_cosim_wrapper.v"
# Calculate compilation order
project calculateorder
set compcmd [project compileall -n]
# Close project
project close
# Compile all files and report error
if [catch {eval $compcmd}] {
    exit -code 1
}
